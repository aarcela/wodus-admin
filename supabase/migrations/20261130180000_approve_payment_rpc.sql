-- Approve a pending payment and advance the member's period in ONE transaction.
--
-- Until now the browser did two writes (payments.status, then profiles), so a
-- failure in between left the payment approved and the member unchanged.
-- This function does both under a row lock on the payment, so:
--   * a stale tab / second staff member / double click gets 'already_reviewed'
--     (the payment is no longer pending) and nothing else runs;
--   * if anything fails, the status change rolls back with the profile update.
--
-- The profile logic is a faithful port of lib/plan-period.ts
-- (buildPaymentApprovedProfileUpdate / buildMembershipActivationFields /
-- getMemberPeriodBalance) and lib/renew-date.ts (nextMonthlyRenewDate):
--   * partial payments: while approved reference_currency_amount for the
--     member's open period is below the plan price, solvency/period are untouched;
--   * full payment: is_solvent = true, usage offset reset, and plan_period_start
--     moves to the next monthly renew date (billing day kept, gym timezone),
--     or to now() for 'period' plans.
--
-- SECURITY DEFINER because it must write profiles for a member other than the
-- caller; authorization is checked explicitly instead of relying on RLS:
-- caller must be admin/manager of the same tenant as the payment and the member.
-- (Same people who can reach /dashboard; RLS also let coaches update payments,
-- but only the web dashboard approves payments and it is admin/manager only.)
-- Triggers still fire, including tr_prevent_staff_trial_readonly, so the
-- expired-trial read-only lock for staff keeps applying as before.

BEGIN;

CREATE OR REPLACE FUNCTION private.add_calendar_months(p_date date, p_months integer)
RETURNS date
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  y integer := extract(year FROM p_date)::integer;
  m integer := extract(month FROM p_date)::integer + p_months;
  d integer := extract(day FROM p_date)::integer;
  last_day integer;
BEGIN
  WHILE m > 12 LOOP
    m := m - 12;
    y := y + 1;
  END LOOP;
  WHILE m < 1 LOOP
    m := m + 12;
    y := y - 1;
  END LOOP;
  last_day := extract(day FROM (make_date(y, m, 1) + interval '1 month' - interval '1 day'))::integer;
  RETURN make_date(y, m, least(d, last_day));
END;
$$;

-- Mirrors nextMonthlyRenewDate(): keeps the billing day, always in the future,
-- evaluated in the gym's timezone. Returns the instant at gym-local midnight.
CREATE OR REPLACE FUNCTION private.next_monthly_renew_start(p_current timestamptz, p_tz text)
RETURNS timestamptz
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
  tz text := COALESCE(NULLIF(btrim(p_tz), ''), 'America/Caracas');
  today date;
  cursor_day date;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_timezone_names WHERE name = tz) THEN
    tz := 'America/Caracas';
  END IF;
  today := (now() AT TIME ZONE tz)::date;

  IF p_current IS NULL THEN
    cursor_day := private.add_calendar_months(today, 1);
  ELSE
    cursor_day := (p_current AT TIME ZONE tz)::date;
    WHILE cursor_day <= today LOOP
      cursor_day := private.add_calendar_months(cursor_day, 1);
    END LOOP;
  END IF;

  RETURN cursor_day::timestamp AT TIME ZONE tz;
END;
$$;

CREATE OR REPLACE FUNCTION public.approve_payment(p_payment_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, private, pg_temp
AS $$
DECLARE
  caller_role text;
  caller_tenant uuid;
  pay record;
  member record;
  plan_price numeric;
  plan_limit text;
  plan_weekly integer;
  paid numeric;
  new_period timestamptz;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
  END IF;

  SELECT role::text, tenant_id INTO caller_role, caller_tenant
  FROM public.profiles WHERE id = auth.uid();
  IF caller_tenant IS NULL OR caller_role NOT IN ('admin', 'manager') THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;

  -- Lock the payment; scoped to the caller's tenant so other gyms look "not found".
  SELECT id, user_id, tenant_id, status::text AS status INTO pay
  FROM public.payments
  WHERE id = p_payment_id AND tenant_id = caller_tenant
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payment not found' USING ERRCODE = 'P0002';
  END IF;

  IF pay.status <> 'pending' THEN
    RETURN jsonb_build_object('status', 'already_reviewed');
  END IF;

  SELECT id, plan, tenant_id, plan_period_start INTO member
  FROM public.profiles
  WHERE id = pay.user_id AND tenant_id = caller_tenant
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Athlete not found' USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.payments SET status = 'approved' WHERE id = pay.id;

  IF member.plan IS NOT NULL THEN
    SELECT COALESCE(price_usd, 0) INTO plan_price
    FROM public.membership_plans WHERE id = member.plan;
    plan_price := COALESCE(plan_price, 0);

    -- Same as getMemberPeriodBalance: approved payments of the member's open period
    -- (this payment is already counted because it was approved above).
    SELECT COALESCE(sum(reference_currency_amount), 0) INTO paid
    FROM public.payments
    WHERE user_id = member.id
      AND status = 'approved'
      AND plan_period_start IS NOT DISTINCT FROM member.plan_period_start;

    -- Partial payment: leave solvency and period untouched.
    IF greatest(0, plan_price - paid) > 0 THEN
      RETURN jsonb_build_object('status', 'approved', 'activated', false);
    END IF;

    SELECT limit_type::text, weekly_limit INTO plan_limit, plan_weekly
    FROM public.membership_plans
    WHERE id = member.plan AND tenant_id = member.tenant_id;
    IF plan_limit IS NULL AND plan_weekly IS NOT NULL AND plan_weekly > 0 THEN
      plan_limit := 'weekly';
    END IF;
  END IF;

  IF plan_limit = 'period' THEN
    new_period := now();
  ELSE
    new_period := private.next_monthly_renew_start(
      member.plan_period_start,
      private.gym_timezone(member.tenant_id)
    );
  END IF;

  UPDATE public.profiles
  SET is_solvent = true,
      plan_period_start = new_period,
      plan_usage_offset = 0,
      plan_usage_offset_week_start = NULL
  WHERE id = member.id;

  RETURN jsonb_build_object('status', 'approved', 'activated', true);
END;
$$;

REVOKE ALL ON FUNCTION public.approve_payment(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_payment(uuid) TO authenticated;

COMMIT;
