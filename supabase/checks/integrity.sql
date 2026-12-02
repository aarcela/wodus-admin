-- Wodus production integrity checks. READ-ONLY: one SELECT, no writes, no functions with side effects.
-- Returns one row per check: check_id, severity, n (rows that break the rule), sample_ids (up to 10 ids), what_it_means.
-- Output holds counts and ids only (profile, class, payment, tenant or booking uuids): no names, emails, phones or references.
-- Run it with the Supabase SQL editor or the `execute_sql` tool. See supabase/checks/README.md.
-- Tested against the production schema snapshot in tests/sql/integrity-checks.test.ts.

WITH
-- Today in each gym's own timezone, the same way expire_monthly_memberships() does it.
gym AS (
  SELECT t.id AS tenant_id,
         (timezone(COALESCE(NULLIF(btrim(t.settings ->> 'timezone'), ''), 'America/Caracas'), now()))::date AS today_local,
         COALESCE(NULLIF(btrim(t.settings ->> 'timezone'), ''), 'America/Caracas') AS tz
  FROM public.tenants t
),
-- Seats used per class: member bookings + guest bookings that are booked or attended (same as class_active_occupancy()).
occupancy AS (
  SELECT c.id AS class_id, c.tenant_id, c.start_time, c.max_capacity, c.is_cancelled,
         (SELECT count(*) FROM public.bookings b WHERE b.class_id = c.id AND b.status IN ('booked', 'attended'))
       + (SELECT count(*) FROM public.guest_bookings g WHERE g.class_id = c.id AND g.status IN ('booked', 'attended')) AS used
  FROM public.classes c
),
-- Approved money on the member's CURRENT period (same sum approve_payment() uses).
paid_this_period AS (
  SELECT p.id AS member_id, p.plan_period_start, m.price_usd,
         COALESCE(sum(pay.reference_currency_amount), 0) AS paid, count(pay.id) AS n_payments
  FROM public.profiles p
  JOIN public.membership_plans m ON m.id = p.plan
  LEFT JOIN public.payments pay
         ON pay.user_id = p.id
        AND pay.status = 'approved'
        AND pay.plan_period_start IS NOT DISTINCT FROM p.plan_period_start
  WHERE p.role = 'member'
  GROUP BY p.id, p.plan_period_start, m.price_usd
),
live_refs AS (
  SELECT id, tenant_id, ai_extracted_reference AS ref,
         lower(regexp_replace(ai_extracted_reference, '[^A-Za-z0-9]', '', 'g')) AS norm
  FROM public.payments
  WHERE ai_extracted_reference IS NOT NULL AND btrim(ai_extracted_reference) <> '' AND status IN ('pending', 'approved')
),
checks AS (
  -- 1. Money in, period not moved ------------------------------------------------------------------------------
  SELECT 'approved_payment_period_not_advanced' AS check_id, 'high' AS severity,
         'Member profile ids whose approved payments on the current period already cover the plan price, so approve_payment should have moved plan_period_start forward but it did not.' AS what_it_means,
         ARRAY(SELECT member_id::text FROM paid_this_period WHERE price_usd > 0 AND n_payments > 0 AND paid >= price_usd ORDER BY 1) AS ids

  UNION ALL
  -- 2. Capacity ------------------------------------------------------------------------------------------------
  SELECT 'class_over_capacity_upcoming', 'high',
         'Class ids (not cancelled, still to start) with more member + guest bookings than seats.',
         ARRAY(SELECT class_id::text FROM occupancy WHERE NOT COALESCE(is_cancelled, false) AND start_time > now() AND used > max_capacity ORDER BY 1)
  UNION ALL
  SELECT 'class_over_capacity_past', 'info',
         'Class ids (already held, not cancelled) that ended up with more bookings than seats. History, not actionable by itself.',
         ARRAY(SELECT class_id::text FROM occupancy WHERE NOT COALESCE(is_cancelled, false) AND start_time <= now() AND used > max_capacity ORDER BY 1)

  UNION ALL
  -- 3. Payment proof references -------------------------------------------------------------------------------
  SELECT 'duplicate_payment_reference_exact', 'high',
         'Payment ids sharing the same proof reference inside one gym while pending or approved. The unique index payments_tenant_reference_live_uniq should make this impossible.',
         ARRAY(SELECT id::text FROM live_refs r WHERE (SELECT count(*) FROM live_refs o WHERE o.tenant_id = r.tenant_id AND o.ref = r.ref) > 1 ORDER BY 1)
  UNION ALL
  SELECT 'duplicate_payment_reference_lookalike', 'medium',
         'Payment ids whose proof reference matches another one in the same gym once case, spaces and dashes are ignored (the unique index does not catch these). Likely the same transfer submitted twice.',
         ARRAY(SELECT id::text FROM live_refs r WHERE r.norm <> ''
                 AND (SELECT count(*) FROM live_refs o WHERE o.tenant_id = r.tenant_id AND o.norm = r.norm) > 1
                 AND (SELECT count(DISTINCT o.ref) FROM live_refs o WHERE o.tenant_id = r.tenant_id AND o.norm = r.norm) > 1 ORDER BY 1)

  UNION ALL
  -- 4. Membership state ---------------------------------------------------------------------------------------
  SELECT 'solvent_but_period_expired', 'medium',
         'Member profile ids still marked up to date although the renew date (or pack validity) passed at least one full day ago. The daily expire_monthly_memberships job should have flipped them.',
         ARRAY(
           SELECT p.id::text
           FROM public.profiles p
           LEFT JOIN public.membership_plans mp ON mp.id = p.plan
           JOIN gym g ON g.tenant_id = p.tenant_id
           WHERE p.role = 'member' AND p.is_solvent = true
             AND (
               (mp.limit_type = 'period' AND mp.validity_days > 0
                 AND ((COALESCE(p.plan_period_start, p.created_at) AT TIME ZONE g.tz)::date + mp.validity_days) < g.today_local)
               OR
               (mp.limit_type IS DISTINCT FROM 'period'
                 AND (CASE WHEN p.plan_period_start IS NOT NULL THEN (p.plan_period_start AT TIME ZONE g.tz)::date
                           ELSE (p.created_at AT TIME ZONE g.tz)::date + 31 END) < g.today_local)
             )
           ORDER BY 1)
  UNION ALL
  SELECT 'not_solvent_but_period_current', 'low',
         'Member profile ids marked NOT up to date although their renew date is more than 5 days away. Either a payment was approved without activating, or the flag was changed by hand.',
         ARRAY(
           SELECT p.id::text
           FROM public.profiles p
           JOIN public.membership_plans mp ON mp.id = p.plan
           JOIN gym g ON g.tenant_id = p.tenant_id
           WHERE p.role = 'member' AND p.is_solvent = false
             AND mp.limit_type IS DISTINCT FROM 'period'
             AND p.plan_period_start IS NOT NULL
             AND (p.plan_period_start AT TIME ZONE g.tz)::date > g.today_local + 5
           ORDER BY 1)
  UNION ALL
  SELECT 'member_has_plan_but_no_period_start', 'low',
         'Member profile ids with a plan but no plan_period_start (the next renew date cannot be computed).',
         ARRAY(SELECT id::text FROM public.profiles WHERE role = 'member' AND plan IS NOT NULL AND plan_period_start IS NULL ORDER BY 1)
  UNION ALL
  SELECT 'approved_payment_not_positive', 'medium',
         'Payment ids that are approved with an amount of zero or less.',
         ARRAY(SELECT id::text FROM public.payments WHERE status = 'approved' AND amount <= 0 ORDER BY 1)
  UNION ALL
  SELECT 'pending_payment_older_than_7_days', 'info',
         'Payment ids of proofs waiting for review for more than 7 days. Operational backlog, not corruption.',
         ARRAY(SELECT id::text FROM public.payments WHERE status = 'pending' AND created_at < now() - interval '7 days' ORDER BY 1)

  UNION ALL
  -- 5. Orphans and cross-gym rows ------------------------------------------------------------------------------
  SELECT 'booking_gym_differs_from_class_gym', 'high',
         'Booking ids whose tenant_id is set but is not the tenant of their class (rows with no tenant_id are reported by rows_without_tenant). A member booked another gym''s class through a direct insert (audit finding 7).',
         ARRAY(SELECT b.id::text FROM public.bookings b JOIN public.classes c ON c.id = b.class_id WHERE b.tenant_id IS NOT NULL AND b.tenant_id IS DISTINCT FROM c.tenant_id ORDER BY 1)
  UNION ALL
  SELECT 'booking_gym_differs_from_member_gym', 'high',
         'Booking ids whose tenant_id is not the tenant of the member who holds them.',
         ARRAY(SELECT b.id::text FROM public.bookings b JOIN public.profiles p ON p.id = b.user_id WHERE b.tenant_id IS NOT NULL AND b.tenant_id IS DISTINCT FROM p.tenant_id ORDER BY 1)
  UNION ALL
  SELECT 'payment_gym_differs_from_member_gym', 'high',
         'Payment ids whose tenant_id is not the tenant of the member they belong to.',
         ARRAY(SELECT pay.id::text FROM public.payments pay JOIN public.profiles p ON p.id = pay.user_id WHERE pay.tenant_id IS NOT NULL AND pay.tenant_id IS DISTINCT FROM p.tenant_id ORDER BY 1)
  UNION ALL
  SELECT 'member_plan_belongs_to_other_gym', 'medium',
         'Profile ids whose plan belongs to a different gym than the profile.',
         ARRAY(SELECT p.id::text FROM public.profiles p JOIN public.membership_plans m ON m.id = p.plan WHERE m.tenant_id IS DISTINCT FROM p.tenant_id ORDER BY 1)
  UNION ALL
  SELECT 'rows_without_tenant', 'medium',
         'Booking, payment and class ids with no tenant_id (row-level security hides them from every gym).',
         ARRAY(SELECT id::text FROM (
                 SELECT id FROM public.bookings WHERE tenant_id IS NULL
                 UNION ALL SELECT id FROM public.payments WHERE tenant_id IS NULL
                 UNION ALL SELECT id FROM public.classes WHERE tenant_id IS NULL) x ORDER BY 1)
  UNION ALL
  SELECT 'staff_without_tenant', 'medium',
         'Profile ids with a staff role (coach, manager, admin) and no gym.',
         ARRAY(SELECT id::text FROM public.profiles WHERE role IN ('coach', 'manager', 'admin') AND tenant_id IS NULL ORDER BY 1)
  UNION ALL
  SELECT 'member_without_tenant', 'low',
         'Profile ids with the member role and no gym (a sign-up that never got a gym code).',
         ARRAY(SELECT id::text FROM public.profiles WHERE role = 'member' AND tenant_id IS NULL ORDER BY 1)
  UNION ALL
  SELECT 'active_gym_without_admin', 'medium',
         'Tenant ids of active, non-demo gyms with no admin or manager profile.',
         ARRAY(SELECT t.id::text FROM public.tenants t WHERE t.is_active AND NOT t.is_demo
                 AND NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.tenant_id = t.id AND p.role IN ('admin', 'manager')) ORDER BY 1)
  UNION ALL
  SELECT 'profile_gym_differs_from_login_gym', 'high',
         'Profile ids whose tenant_id differs from the gym recorded in the login account (app_metadata.tenant_id), where that gym still exists. Means the profile was moved to another gym (or lost its gym) after sign-up (audit findings 1 and 3). Compare with the support history before assuming abuse.',
         ARRAY(SELECT p.id::text FROM public.profiles p JOIN auth.users u ON u.id = p.id
                 WHERE NULLIF(u.raw_app_meta_data ->> 'tenant_id', '') IS NOT NULL
                   AND EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = (u.raw_app_meta_data ->> 'tenant_id')::uuid)
                   AND p.tenant_id IS DISTINCT FROM (u.raw_app_meta_data ->> 'tenant_id')::uuid ORDER BY 1)
  UNION ALL
  SELECT 'login_points_to_deleted_gym', 'low',
         'Profile ids whose login account names a gym (app_metadata.tenant_id) that no longer exists. Left over from deleting a gym: the account can still sign in but sees nothing.',
         ARRAY(SELECT p.id::text FROM public.profiles p JOIN auth.users u ON u.id = p.id
                 WHERE NULLIF(u.raw_app_meta_data ->> 'tenant_id', '') IS NOT NULL
                   AND NOT EXISTS (SELECT 1 FROM public.tenants t WHERE t.id = (u.raw_app_meta_data ->> 'tenant_id')::uuid) ORDER BY 1)
  UNION ALL
  SELECT 'login_gym_comes_from_user_editable_metadata', 'medium',
         'Profile ids whose login account has NO app_metadata.tenant_id but does carry a tenant_id in raw_user_meta_data, which the user controls. These joined a gym through the open path in handle_new_user (audit finding 3).',
         ARRAY(SELECT p.id::text FROM public.profiles p JOIN auth.users u ON u.id = p.id
                 WHERE NULLIF(u.raw_app_meta_data ->> 'tenant_id', '') IS NULL
                   AND NULLIF(u.raw_user_meta_data ->> 'tenant_id', '') IS NOT NULL ORDER BY 1)

  UNION ALL
  -- 6. Waitlist --------------------------------------------------------------------------------------------------
  SELECT 'waitlist_active_but_already_booked', 'medium',
         'Waitlist entry ids still active for a member who already holds a booking in that class.',
         ARRAY(SELECT w.id::text FROM public.class_waitlist w
                 WHERE w.status = 'active' AND EXISTS (SELECT 1 FROM public.bookings b WHERE b.class_id = w.class_id AND b.user_id = w.user_id) ORDER BY 1)
  UNION ALL
  SELECT 'waitlist_stuck_with_free_seat', 'medium',
         'Waitlist entry ids still active for an upcoming class that has a free seat. Promotion should have fired.',
         ARRAY(SELECT w.id::text FROM public.class_waitlist w JOIN occupancy o ON o.class_id = w.class_id
                 WHERE w.status = 'active' AND NOT COALESCE(o.is_cancelled, false) AND o.start_time > now() AND o.used < o.max_capacity ORDER BY 1)
  UNION ALL
  SELECT 'waitlist_active_on_finished_class', 'low',
         'Waitlist entry ids still active for a class that already started or was cancelled.',
         ARRAY(SELECT w.id::text FROM public.class_waitlist w JOIN public.classes c ON c.id = w.class_id
                 WHERE w.status = 'active' AND (c.start_time <= now() OR COALESCE(c.is_cancelled, false)) ORDER BY 1)

  UNION ALL
  -- 7. Database safety nets that must stay in place -----------------------------------------------------------
  SELECT 'safety_index_missing_or_invalid', 'high',
         'Names of required unique indexes that are missing or invalid: payments_tenant_reference_live_uniq, class_waitlist_one_active_per_member, bookings_user_id_class_id_key.',
         ARRAY(SELECT n FROM unnest(ARRAY['payments_tenant_reference_live_uniq', 'class_waitlist_one_active_per_member', 'bookings_user_id_class_id_key']) AS n
                 WHERE NOT EXISTS (SELECT 1 FROM pg_class i JOIN pg_index x ON x.indexrelid = i.oid JOIN pg_namespace s ON s.oid = i.relnamespace
                                    WHERE s.nspname = 'public' AND i.relname = n AND x.indisvalid AND x.indisunique) ORDER BY 1)
  UNION ALL
  SELECT 'application_trigger_disabled', 'high',
         'Names (table.trigger) of application triggers on public tables that are disabled. Guards such as profiles_guard_member_update and prevent_staff_trial_readonly depend on them.',
         ARRAY(SELECT c.relname || '.' || t.tgname FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_namespace s ON s.oid = c.relnamespace
                 WHERE s.nspname = 'public' AND NOT t.tgisinternal AND t.tgenabled = 'D' ORDER BY 1)
  UNION ALL
  SELECT 'public_table_without_rls', 'high',
         'Names of public tables with row-level security switched off.',
         ARRAY(SELECT c.relname FROM pg_class c JOIN pg_namespace s ON s.oid = c.relnamespace
                 WHERE s.nspname = 'public' AND c.relkind IN ('r', 'p') AND NOT c.relrowsecurity ORDER BY 1)
)
SELECT check_id,
       severity,
       cardinality(ids) AS n,
       ids[1:10] AS sample_ids,
       what_it_means
FROM checks
ORDER BY CASE severity WHEN 'high' THEN 0 WHEN 'medium' THEN 1 WHEN 'low' THEN 2 ELSE 3 END, check_id;
