# Security audit of production (read-only) and hardening proposal

Audit date: 2026-12-01 (Caracas). Project `mcbzisibacsjtumkfpad`. Method: catalog `SELECT`s, `pg_get_functiondef`, `get_advisors`
(security and performance), counts only. No application rows were read, nothing was changed or tested against production.
Findings marked "by code reading" were not exploited; that would need a write, which this audit did not do.

**Status: PROPOSAL. Do not merge before review. Nothing here has been applied to production.**

## 1. Can someone who is not logged in read or change another person's data right now?

**No, not by any path I found.** Every SECURITY DEFINER function that `anon` can execute either raises for a caller with no
user (`auth.uid() IS NULL`, or `same_tenant()` / `is_tenant_staff()` returning false), or returns only a boolean / number
for a tenant or class UUID you pass in. Every table has RLS and the only policy for `anon` is `tenants_select_anon` (intended).

What an anonymous visitor can do today:

- Read every row and every column of `public.tenants` (intended, see section 4).
- Learn, for a tenant or class UUID, a few non-personal facts: `are_milestones_enabled`, `are_milestone_pushes_enabled`,
  `get_milestone_thresholds`, `tenant_member_bookings_allowed` (is the trial expired more than 7 days), `class_active_occupancy` (seat count).

**The real risk is one step later: a logged-in account.** Anyone who gets an account (self-registered or staff) reaches the
cross-tenant and member-level problems in section 3. Whether an outsider can get an account depends on one Supabase Auth
setting I cannot read from SQL: **"Allow new users to sign up"** (Dashboard > Authentication > Sign In / Providers).
All three apps create accounts through server routes with the service role, so this switch can be turned off without
breaking registration. Evidence it may be on: 2 of 123 auth users have a confirmation email recorded and no tenant in
`app_metadata`, which is how a direct sign-up looks (probably internal accounts, but unverified).

## 2. Function exposure (task 1)

Public functions executable by `anon` or `PUBLIC`: **49** (29 callable functions, 20 trigger functions). Private schema: `anon` has no
USAGE on `private`, so its 6 functions without a grant restriction cannot be reached by `anon`; `private` is not in the REST
schema list (the advisor does not flag it). Supabase-managed schemas (`auth`, `extensions`, `graphql_public`, `realtime`, `storage`) are untouched.

Legend: D = SECURITY DEFINER, I = INVOKER, T = trigger function (cannot be called as an RPC; Postgres refuses).
"Guard" = what stops an anonymous caller. Severity is for the anonymous path as it exists today.

| Function | Kind | Guard inside the function | Anonymous impact | Sev. | Clients that call it (all logged in) | Fix |
|---|---|---|---|---|---|---|
| coach_get_roster | D | `same_tenant()` + coach/staff, raises | none (raises) | Low | box-wave coachService (user session) | revoke anon/PUBLIC |
| coach_add_member_to_class | D | `auth.uid()` + `same_tenant()` + coach/staff | none | Low | box-wave coachService | revoke anon/PUBLIC |
| coach_update_booking_status | D | `same_tenant()` + coach/staff (no explicit uid check, but `same_tenant(NULL)` is false) | none | Low | box-wave coachService | revoke anon/PUBLIC |
| coach_search_members | D | `auth.uid()` + `same_tenant()` + coach/staff | none | Low | box-wave coachService | revoke anon/PUBLIC |
| coach_add_guest_to_class | D | `auth.uid()` + `same_tenant()` + coach/staff | none | Low | box-wave coachService | revoke anon/PUBLIC |
| coach_list_class_guests | D | `auth.uid()` + `same_tenant()` + coach/staff | none | Low | box-wave coachService | revoke anon/PUBLIC |
| coach_list_recent_guests | D | `auth.uid()` + staff/coach | none | Low | box-wave coachService | revoke anon/PUBLIC |
| coach_remove_guest_from_class | D | `auth.uid()` + `same_tenant()` + coach/staff | none | Low | box-wave coachService | revoke anon/PUBLIC |
| coach_update_guest_booking_status | D | `auth.uid()` + `same_tenant()` + coach/staff | none | Low | box-wave coachService | revoke anon/PUBLIC |
| member_payment_status | D | `private.caller_can_read_payment_status` (self or same-gym staff) | none | Low | box-wave bookingService; admin athlete page (user session); admin API route (service role) | revoke anon/PUBLIC |
| members_payment_status | D | caller must be staff of a gym, results limited to that gym | none | Low | admin classService (user session) | revoke anon/PUBLIC |
| overdue_members_today | D | caller must be admin/manager of `p_tenant` | none | Low | admin dashboardService (user session) | revoke anon/PUBLIC |
| class_active_occupancy | D | none | seat count for any class UUID | Low | admin API routes (user session and service role) | revoke anon/PUBLIC |
| tenant_member_bookings_allowed | D | none | trial-expired flag for any tenant UUID (the same data is already in anon-readable `tenants`) | Low | called inside DB functions only | revoke anon/PUBLIC |
| are_milestones_enabled / are_milestone_pushes_enabled / get_milestone_thresholds | D | none | milestone settings for any tenant UUID | Low | no client calls (DB internal) | revoke anon/PUBLIC |
| tenant_feature_on | D | uses caller's own tenant | none (NULL tenant, returns the fallback) | Low | used in RLS policies (authenticated only) | revoke anon/PUBLIC |
| current_tenant_id, current_user_role, is_tenant_staff, is_tenant_admin_staff, same_tenant, insert_tenant_allowed, is_staff, tenant_id | D / I | read only the caller's own profile or JWT | none (NULL or false) | Low | RLS policies (authenticated only) | revoke anon/PUBLIC, keep authenticated (policies need it) |
| get_tenant_wod | I | none, relies on RLS on `wods`; `anon` has no policy on `wods` | empty result | Low | no client calls it | revoke anon/PUBLIC |
| attach_set_tenant_id_trigger, sync_tenant_id_triggers | I | none (run DDL; fail for non-owners) | none (permission error) | Low | no client calls them | service_role only |
| 20 trigger functions: handle_new_user, profiles_guard_member_update, prevent_staff_trial_readonly, purge_profile_dependents, set_tenant_id_from_profile, set_tenant_id_from_jwt, trg_maybe_activate_from_class, trg_maybe_activate_from_profile, check_class_count_milestone, create_tenant_checkin_code_row, enforce_post_likes_tenant, enqueue_waitlist_promotion_notification, handle_post_like_change, set_pr_record_type_and_unit, set_updated_at, touch_member_intervention, touch_pilot_baseline, update_post_stats, validate_intervention_event_tenant, rls_auto_enable | T | n/a | none (cannot be invoked as RPC) | Low (advisor noise) | run by triggers | revoke anon/PUBLIC now; revoke authenticated later (stage 2) |

None of the 29 callable functions is needed by `anon`: sign-up and plan picking go through `/api/auth/*` and `/api/public/*` routes on the
service role, and the only anonymous table read (`tenants`) is a policy, not a function. `get_tenant_wod` is not used by the apps.

## 3. Logged-in callers across gyms (task 2), by code reading

Ordered by severity. "Reach" = who can do it.

| # | Sev. | Finding | Reach | Definite? | Fix |
|---|---|---|---|---|---|
| 1 | **High** (Critical if a staff account is compromised) | **Staff can rewrite their own `profiles.role` and `tenant_id`.** `profiles_update_own` allows any column on your own row. The guard trigger `profiles_guard_member_update` resets sensitive columns only for members; it returns early when `is_tenant_staff()` (coach, manager, admin). So a coach can set `role='admin'`, or any staff can set `tenant_id` to another gym's id (tenant ids are readable by anon in `tenants`) and become admin of that gym. Members are protected: the guard resets role, tenant_id, is_solvent, plan, inscription_*, discount, salary_tier_id, admin_note. | 19 accounts today (8 admin, 4 manager, 7 coach) | Yes (read the trigger and the policy) | Proposals block A |
| 2 | **High** | **Any member can read every other member's full profile in their gym.** `profiles_select` is `id = auth.uid() OR same_tenant(tenant_id)`, all columns, including `has_medical_condition`, `medical_condition_text`, `allergies_text`, `injury_text`, emergency contact, `birth_date`, `weight_kg`, `phone`, `instagram`, `admin_note`. The community lists need names and avatars only. | Any member of a gym (104 today) | Yes | Needs a decision and an app change: members read a narrow view (`id, full_name, avatar_url, role`); full rows only for self and staff. Not in the SQL. |
| 3 | **High, to verify** | **Self sign-up can pick any gym.** `handle_new_user` took `tenant_id` from `raw_user_meta_data`, which the user controls. With sign-up open, a stranger could join any gym and, via #2, read its members' data. | Anyone, if Auth sign-up is enabled | Fixed in the migration (tenant from `app_metadata` only). Turning sign-up off is the stronger fix. | Migration section 5; dashboard toggle |
| 4 | **Medium-High** | **A member can create a payment already `approved`.** `payments_insert_own` checks only `tenant` and `user_id`; the app sends `status:'pending'` but nothing enforces it. Approved rows feed revenue reports and `approve_payment`'s "paid so far" total, so they can trigger early activation. They do not change `is_solvent` or the plan by themselves. | Any member | Yes | Proposals block B |
| 5 | **Medium** | **Coaches can approve or edit payments** through the API: `payments_update_staff` uses `is_tenant_staff()` (includes coach). Andres decided coaches do not approve payments; the UI hides it but the database allows it. `approve_payment` itself is correctly admin/manager only. | 7 coaches | Yes | Proposals block B |
| 6 | **Medium** | **Gym admins can edit their own gym's billing columns** (`platform_plan`, `trial_ends_at`, `is_active`, `ai_monthly_question_limit`, `owner_user_id` ...) through the API because `tenants_update_admin` is column-agnostic. The apps change these only with the service role. Extends a trial or switches plan without paying. | Gym admins | Yes | Proposals block C |
| 7 | **Medium** | **Members can write their own bookings directly.** `bookings_insert/update/delete_own_or_staff` allow `user_id = auth.uid()`: skips `book_class` (capacity, plan limits, payment block, booking window), lets a member mark themselves `attended` (streaks, milestones, class-pack usage) or delete after the cancel window. The insert check looks at the row's `tenant_id`, not the class's, so a booking can also point at another gym's class (shows in that gym's roster, takes a seat). Apps only use the RPCs (box-wave) or the service role (admin). | Any member | Yes | Proposals block D |
| 8 | Low-Medium | `member_interventions` insert/update policies compare `member_profile.tenant_id = member_profile.tenant_id` (always true), so staff can attach interventions to members or assignees of other gyms if they know the UUID. | Staff | Yes | Proposals block E |
| 9 | Low | `profiles_insert_own` lets a logged-in user insert their own profile row with any role and tenant, if none exists. Today no account is without a profile (0 orphans) and the app deletes the auth user with the profile, so it is not reachable now. No client inserts profiles. | Needs an orphaned account | Yes | Proposals block F |
| 10 | Low | Members can overwrite their own payment proof file after submitting (`payment_proofs_update_own`; the app uploads with `upsert: true`). Evidence tampering after approval. | Any member | Yes | Decision: unique file name per proof in the app, then drop the update policy |
| 11 | Low | `post_likes_insert` only checks the tenant, so a member can insert a like on behalf of another user. | Any member | Yes | Add `user_id = auth.uid()` (cosmetic) |
| 12 | Info | Orphan storage policies for a `community` bucket that does not exist. | none | Yes | Proposals block G |

Checked and fine: all 42 public tables have RLS; SELECT policies on payments, bookings, classes, expenses, incomes, box_settings, feedback and
the others filter by `same_tenant`; `payment-proofs` bucket is private with a path rule of `<member id>/...` and staff read limited to members
of their own gym; `avatars` bucket is public by design (images only, 100 KB, jpeg/png); `approve_payment`, `book_class`,
`cancel_booking`, `join_class_waitlist`, `check_in_athlete`, `rotate_checkin_code`, `set_accept_legacy_qr` all check the caller;
the `real_tenants` and `v_personal_*` views use `security_invoker`; `app_metadata.is_admin` (HQ) cannot be set by users;
no `USING (true)` policy exists except `tenants_select_anon`.

## 4. What `anon` can read in `tenants` (intentional policy, not a bug)

All rows and all 24 columns: `id, name, slug, plan_type, settings, created_at, timezone, platform_plan, platform_plan_started_at,
trial_ends_at, is_active, deactivated_at, deactivation_reason, ai_monthly_question_limit, signup_source, owner_user_id, activated_at,
last_staff_login_at, inactive_flagged_at, trial_extended_days, is_demo, demo_expires_at, demo_label, demo_source`.

Public by nature for a gym picker: `id, name, slug, timezone, is_active`.
Not needed by an anonymous visitor and worth hiding (decision for Andres):

- `owner_user_id` (account id of the owner, a person)
- `settings` (JSON): gym support WhatsApp, terms text, payment-overdue rules, currencies and exchange-rate config, features, onboarding state, palette
- commercial and lifecycle data of each gym: `platform_plan`, `platform_plan_started_at`, `trial_ends_at`, `trial_extended_days`, `activated_at`,
  `last_staff_login_at`, `inactive_flagged_at`, `deactivated_at`, `deactivation_reason`, `signup_source`, `ai_monthly_question_limit`, `is_demo`, `demo_*`
  (a competitor can see who is on trial, who went inactive and why, and when)

Option: replace the anon policy with a view `public.tenants_public (id, name, slug, timezone, is_active, plus the palette if the join screen shows it)`
and revoke `anon` SELECT on `tenants`. Needs a check of what box-wave reads before login (`AppSessionContext` reads `tenants` after login with the
user's own policy), so I did not include it in the SQL. I can prepare it once the pre-login screens are confirmed.

## 5. Supabase advisors (task 3)

Security (4 groups; the first two are covered by this PR):

- `anon_security_definer_function_executable` WARN x37, covered (migration section 1).
- `function_search_path_mutable` WARN x10, covered (section 4).
- `authenticated_security_definer_function_executable` WARN x46: partly open by design (RPCs the apps call, helpers used by RLS). Stage 2 below.
- `rls_enabled_no_policy` INFO x7: `hq_import_jobs, notification_outbox, platform_expenses, platform_incomes, platform_payments, product_events, tenant_signups`.
  Intended: no policy means service role only. Nothing to fix.
- `auth_leaked_password_protection` WARN: disabled. This is a Pro-plan Auth setting; the org is on Free, so it cannot be turned on until the plan changes. Not in the SQL.

Performance (not part of this PR): `unindexed_foreign_keys` x47, `auth_rls_initplan` x35 (policies call `auth.uid()` without the `(select ...)` wrapper, re-evaluated per row),
`multiple_permissive_policies` x5, `unused_index` x8. Worth a separate pass; none is a security issue.

## 6. What the migration does (and does not)

File: `supabase/migrations/20261201120000_security_hardening.sql`, one transaction, safe to re-run.

1. `REVOKE EXECUTE ... FROM PUBLIC, anon` on 49 public functions; `GRANT ... TO authenticated, service_role` so nothing a logged-in user or the server uses stops working. Two DDL helpers go to service_role only.
   Note: revoking from `anon` alone would not work because the grant comes through `PUBLIC`.
2. Four private helper functions (payment status) become callable only through their SECURITY DEFINER wrappers and service_role.
3. `TRUNCATE, TRIGGER, REFERENCES` removed from `anon` and `authenticated` on all public tables; `INSERT, UPDATE, DELETE` removed from `anon`. RLS remains the access control.
4. `search_path` pinned on the 10 mutable functions.
5. `handle_new_user` reads the gym only from `app_metadata`. Every creation path in the code (`/api/auth/register`, `/api/admin/users`, `provision/users`, `gym-signup`, HQ admins, demo factory) sets both `app_metadata.tenant_id` and `user_metadata.tenant_id`, so nothing relies on the user-metadata fallback.
6. Safe default privileges for future objects.

Not touched: `tenants_select_anon`, any RLS policy, `graphql_public`, `storage`, `realtime`, `auth`.

Why it should not break the apps: every RPC the apps call (box-wave: `book_class`, `cancel_booking`, `join_class_waitlist`, `leave_class_waitlist`, `check_in_athlete`, `get_my_streak`,
`member_payment_status`, the `coach_*` set; admin: `approve_payment`, `rotate_checkin_code`, `set_accept_legacy_qr`, `members_payment_status`, `overdue_members_today`,
`member_payment_status`, `class_active_occupancy`) is called with a logged-in user session or the service role, and both keep EXECUTE. The landing page calls no RPC. The mobile app uses the
anon key only before login, where it calls no RPC. Trigger functions keep working because Postgres checks EXECUTE only when a trigger is created, and `supabase_auth_admin` is granted `handle_new_user` explicitly anyway.

How to apply (after review): run the SQL file in the Supabase SQL editor (do not use `supabase db push`; history is out of sync). Then test, in this order: member login in the app, book / cancel a class, QR check-in,
coach roster, admin payment approval, admin dashboard overdue list, new member registration from the app. Undo: `supabase/proposals/20261201120000_security_hardening_UNDO.sql`
(restores each function's previous ACL exactly, the table grants, search_path and the old `handle_new_user`).

## 7. Left out of the migration, with reasons

| Item | Why it is not in the migration | Needs |
|---|---|---|
| Blocks A to G of `supabase/proposals/20261201120500_security_hardening_guards_PROPOSED.sql` | They change behaviour (triggers and policies), not just grants. I read every client call that could be affected (no client inserts profiles; members write payments only with `pending`; billing columns only change through service-role routes; bookings only through RPCs or service role) but I could not run them on a copy because there is no test project. | Andres: yes/no per block, then a run on a staging copy (or the SQL editor inside a transaction rolled back first) with the checklist above |
| Narrow member read of profiles (finding #2) | Needs an app change (members read a view or RPC for the community list). | Decision + box-wave PR; a new app build (no OTA) |
| `tenants` view for anon (section 4) | Needs confirmation of what the pre-login screens read. | Decision |
| Turn off public sign-up | Dashboard setting, not SQL | Andres, one click, then test member registration from the app |
| Stage 2: revoke `authenticated` EXECUTE on trigger functions and RLS helpers that no client calls (about 24) | Low value, and I cannot prove on production that Postgres never checks it in some path; do it on staging first. | Staging run |
| Revoke `anon` SELECT on all tables except `tenants` | RLS already returns nothing; revoking turns empty results into permission errors, which could change client behaviour before login. | Check pre-login screens |
| Unique proof file name per payment and drop `payment_proofs_update_own` | Needs an app change | box-wave PR |
| Leaked-password protection | Pro plan | Plan decision |
