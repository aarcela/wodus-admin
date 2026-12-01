-- Security hardening, PART 2 (PROPOSED, needs a decision from Andres and a test on a staging copy before it is run).
-- NOT in supabase/migrations on purpose: it changes behaviour (guards and policies), not just grants.
-- Not applied to production. Each block is independent, so Andres can accept them one by one.
-- Run by hand in the Supabase SQL editor (production's migration history does not match the repo).
--
-- What each block fixes (details and evidence in supabase/migrations/README-security-hardening.md):
--   A  A coach (or admin/manager) can rewrite their OWN profile role and tenant_id (self-promotion to admin, jump
--      into any other gym). Coaches can also change is_solvent / plan on any member of their gym.
--   B  A member can insert a payment row with status 'approved' (the app sends 'pending', but nothing enforces it).
--      Coaches can UPDATE payments (approve) through the API even though they should not approve payments.
--   C  A gym admin can edit their own gym's billing columns (platform_plan, trial_ends_at, is_active ...) through the API.
--   D  A member can insert / update / delete their own bookings directly, skipping book_class (capacity, payment block,
--      booking window), mark themselves 'attended', or book into another gym's class (the row tenant_id is checked,
--      the class's tenant is not).
--   E  member_interventions policies compare a column to itself (tenant_id = tenant_id), so they never check the tenant.
--   F  profiles_insert_own lets a logged-in user insert their own profile row with any role and tenant if no row exists.
--   G  Orphan storage policies for a 'community' bucket that does not exist.

BEGIN;

-- A. profiles: stop self-promotion and cross-gym moves; coaches cannot touch money / role fields ---------------
CREATE OR REPLACE FUNCTION public.profiles_guard_member_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_role text;
BEGIN
  -- Service role / SQL editor / system: no JWT subject, unchanged behaviour.
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT p.role::text INTO v_role FROM public.profiles p WHERE p.id = auth.uid();

  IF v_role IN ('admin', 'manager') THEN
    -- Admins and managers may edit other people in their gym (the RLS policy limits the gym),
    -- but never change their own role or move themselves to another gym.
    IF NEW.id = auth.uid() THEN
      NEW.role := OLD.role;
      IF OLD.tenant_id IS NOT NULL THEN
        NEW.tenant_id := OLD.tenant_id;
      END IF;
    END IF;
    RETURN NEW;
  END IF;

  IF v_role = 'coach' THEN
    -- Coaches: sensitive fields are read-only on every row. admin_note stays editable on other people.
    NEW.role := OLD.role;
    NEW.tenant_id := OLD.tenant_id;
    NEW.is_solvent := OLD.is_solvent;
    NEW.plan := OLD.plan;
    NEW.inscription_plan := OLD.inscription_plan;
    NEW.inscription_paid := OLD.inscription_paid;
    NEW.inscription_cost := OLD.inscription_cost;
    NEW.discount := OLD.discount;
    NEW.salary_tier_id := OLD.salary_tier_id;
    IF NEW.id = auth.uid() THEN
      NEW.admin_note := OLD.admin_note;
    END IF;
    RETURN NEW;
  END IF;

  -- Members (unchanged behaviour): only their own row, sensitive fields locked.
  IF NEW.id <> auth.uid() THEN
    RAISE EXCEPTION 'Members may only update their own profile';
  END IF;

  NEW.role := OLD.role;
  NEW.tenant_id := OLD.tenant_id;
  NEW.is_solvent := OLD.is_solvent;
  NEW.plan := OLD.plan;
  NEW.inscription_plan := OLD.inscription_plan;
  NEW.inscription_paid := OLD.inscription_paid;
  NEW.inscription_cost := OLD.inscription_cost;
  NEW.discount := OLD.discount;
  NEW.salary_tier_id := OLD.salary_tier_id;
  NEW.admin_note := OLD.admin_note;
  RETURN NEW;
END;
$function$;

-- F. Profiles are created by the handle_new_user trigger and by the service role; no client inserts a profile.
DROP POLICY IF EXISTS profiles_insert_own ON public.profiles;

-- B. payments: members can only create pending proofs; only admin/manager can change a payment --------------
CREATE OR REPLACE FUNCTION public.payments_guard_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR public.is_tenant_staff() THEN
    RETURN NEW;
  END IF;
  NEW.status := 'pending';
  NEW.admin_note := NULL;
  NEW.rejection_reason := NULL;
  RETURN NEW;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.payments_guard_insert() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.payments_guard_insert() TO authenticated, service_role;

DROP TRIGGER IF EXISTS payments_guard_insert ON public.payments;
CREATE TRIGGER payments_guard_insert
  BEFORE INSERT ON public.payments
  FOR EACH ROW EXECUTE FUNCTION public.payments_guard_insert();

ALTER POLICY payments_update_staff ON public.payments
  USING (public.same_tenant(tenant_id) AND public.is_tenant_admin_staff())
  WITH CHECK (public.insert_tenant_allowed(tenant_id));

-- C. tenants: a gym admin cannot edit billing / lifecycle columns through the API (service role still can) ---
CREATE OR REPLACE FUNCTION public.tenants_guard_billing_columns()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.role() IS DISTINCT FROM 'authenticated' THEN
    RETURN NEW;
  END IF;
  NEW.platform_plan := OLD.platform_plan;
  NEW.platform_plan_started_at := OLD.platform_plan_started_at;
  NEW.trial_ends_at := OLD.trial_ends_at;
  NEW.trial_extended_days := OLD.trial_extended_days;
  NEW.is_active := OLD.is_active;
  NEW.deactivated_at := OLD.deactivated_at;
  NEW.deactivation_reason := OLD.deactivation_reason;
  NEW.ai_monthly_question_limit := OLD.ai_monthly_question_limit;
  NEW.owner_user_id := OLD.owner_user_id;
  NEW.activated_at := OLD.activated_at;
  NEW.signup_source := OLD.signup_source;
  NEW.is_demo := OLD.is_demo;
  NEW.demo_expires_at := OLD.demo_expires_at;
  NEW.demo_label := OLD.demo_label;
  NEW.demo_source := OLD.demo_source;
  RETURN NEW;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.tenants_guard_billing_columns() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.tenants_guard_billing_columns() TO authenticated, service_role;

DROP TRIGGER IF EXISTS tenants_guard_billing_columns ON public.tenants;
CREATE TRIGGER tenants_guard_billing_columns
  BEFORE UPDATE ON public.tenants
  FOR EACH ROW EXECUTE FUNCTION public.tenants_guard_billing_columns();

-- D. bookings: members book, cancel and check in only through the RPCs (book_class, cancel_booking, check_in_athlete) --
DROP POLICY IF EXISTS bookings_insert_own_or_staff ON public.bookings;
DROP POLICY IF EXISTS bookings_update_own_or_staff ON public.bookings;
DROP POLICY IF EXISTS bookings_delete_own_or_staff ON public.bookings;

CREATE POLICY bookings_insert_staff ON public.bookings FOR INSERT TO authenticated
  WITH CHECK (public.is_tenant_staff() AND public.insert_tenant_allowed(tenant_id));
CREATE POLICY bookings_update_staff ON public.bookings FOR UPDATE TO authenticated
  USING (public.same_tenant(tenant_id) AND public.is_tenant_staff())
  WITH CHECK (public.insert_tenant_allowed(tenant_id));
CREATE POLICY bookings_delete_staff ON public.bookings FOR DELETE TO authenticated
  USING (public.same_tenant(tenant_id) AND public.is_tenant_staff());

CREATE OR REPLACE FUNCTION public.bookings_guard_class_tenant()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_class_tenant uuid;
BEGIN
  IF auth.role() IS DISTINCT FROM 'authenticated' THEN
    RETURN NEW;
  END IF;
  SELECT c.tenant_id INTO v_class_tenant FROM public.classes c WHERE c.id = NEW.class_id;
  IF v_class_tenant IS DISTINCT FROM NEW.tenant_id THEN
    RAISE EXCEPTION 'Class not found' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.bookings_guard_class_tenant() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.bookings_guard_class_tenant() TO authenticated, service_role;

DROP TRIGGER IF EXISTS bookings_guard_class_tenant ON public.bookings;
CREATE TRIGGER bookings_guard_class_tenant
  BEFORE INSERT OR UPDATE OF class_id, tenant_id ON public.bookings
  FOR EACH ROW EXECUTE FUNCTION public.bookings_guard_class_tenant();

-- E. member_interventions: check the member and the assignee against the caller's gym (was: column = itself) ----
ALTER POLICY member_interventions_insert_staff ON public.member_interventions
  WITH CHECK (
    public.insert_tenant_allowed(tenant_id)
    AND public.is_tenant_staff()
    AND EXISTS (
      SELECT 1 FROM public.profiles mp
      WHERE mp.id = member_interventions.member_id
        AND mp.tenant_id = public.current_tenant_id()
        AND mp.role = 'member'::user_role
    )
    AND (
      assigned_to IS NULL
      OR EXISTS (
        SELECT 1 FROM public.profiles ap
        WHERE ap.id = member_interventions.assigned_to
          AND ap.tenant_id = public.current_tenant_id()
          AND ap.role = ANY (ARRAY['coach'::user_role, 'manager'::user_role, 'admin'::user_role])
      )
    )
  );

ALTER POLICY member_interventions_update_staff ON public.member_interventions
  WITH CHECK (
    public.insert_tenant_allowed(tenant_id)
    AND public.is_tenant_staff()
    AND (
      assigned_to IS NULL
      OR EXISTS (
        SELECT 1 FROM public.profiles ap
        WHERE ap.id = member_interventions.assigned_to
          AND ap.tenant_id = public.current_tenant_id()
          AND ap.role = ANY (ARRAY['coach'::user_role, 'manager'::user_role, 'admin'::user_role])
      )
    )
  );

-- G. orphan storage policies: there is no 'community' bucket and no code uses one -------------------------------
DROP POLICY IF EXISTS community_read_tenant ON storage.objects;
DROP POLICY IF EXISTS community_upload_own ON storage.objects;
DROP POLICY IF EXISTS community_delete_own_or_staff ON storage.objects;

COMMIT;
