-- Security hardening: restrict anonymous (and PUBLIC) access to database functions.
-- PROPOSAL. Do not merge or apply before review by Andres. Not applied to production.
--
-- Scope (only changes verified safe against the code in wodus-admin and box-wave):
--   1. REVOKE EXECUTE from PUBLIC and anon on 49 functions in schema public.
--      authenticated and service_role keep EXECUTE, so every RPC the apps call keeps working
--      (all callers use a logged-in user session or the service role; see README-security-hardening.md).
--   2. Lock the private helper functions that read payment status so only service_role and the
--      owner (postgres, via SECURITY DEFINER wrappers) can call them.
--   3. Remove TRUNCATE / TRIGGER / REFERENCES from anon and authenticated on every public table, and
--      INSERT / UPDATE / DELETE from anon (RLS already denies these; this removes the single point of failure).
--      PostgREST never issues TRUNCATE, TRIGGER or REFERENCES statements.
--   4. Pin search_path on the 10 functions the Supabase linter flags as mutable.
--   5. handle_new_user: take the gym (tenant_id) only from app_metadata, which only the server can set,
--      never from user_metadata, which any self-registered user can set.
--   6. Make future objects safe by default (anon no longer gets EXECUTE or table writes automatically).
--
-- This migration does NOT touch: tenants_select_anon (intentional), graphql_public, storage, realtime,
-- auth, extensions, or any RLS policy. Run it by hand in the Supabase SQL editor (production's migration
-- history does not match the repo, so do not use `supabase db push`).
-- Undo: see supabase/proposals/20261201120000_security_hardening_UNDO.sql

BEGIN;

-- 1. Functions in public: remove anon + PUBLIC, keep authenticated + service_role ------------------------
REVOKE EXECUTE ON FUNCTION public.are_milestone_pushes_enabled(p_tenant_id uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.are_milestones_enabled(p_tenant_id uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.attach_set_tenant_id_trigger(p_table text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.check_class_count_milestone() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.class_active_occupancy(p_class_id uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.coach_add_guest_to_class(p_class_id uuid, p_full_name text, p_whatsapp text, p_instagram text, p_guest_athlete_id uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.coach_add_member_to_class(p_class_id uuid, p_member_id uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.coach_get_roster(p_class_id uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.coach_list_class_guests(p_class_id uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.coach_list_recent_guests(p_limit integer) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.coach_remove_guest_from_class(p_guest_booking_id uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.coach_search_members(p_class_id uuid, p_query text, p_limit integer) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.coach_update_booking_status(p_booking_id uuid, p_status text, p_override boolean) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.coach_update_guest_booking_status(p_guest_booking_id uuid, p_status text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.create_tenant_checkin_code_row() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.current_tenant_id() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.current_user_role() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.enforce_post_likes_tenant() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.enqueue_waitlist_promotion_notification() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.get_milestone_thresholds(p_tenant_id uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.get_tenant_wod(p_tenant_id uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.handle_post_like_change() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.insert_tenant_allowed(row_tenant_id uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_staff() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_tenant_admin_staff() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_tenant_staff() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.member_payment_status(p_tenant uuid, p_member uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.members_payment_status(p_member_ids uuid[]) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.overdue_members_today(p_tenant uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.prevent_staff_trial_readonly() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.profiles_guard_member_update() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.purge_profile_dependents() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.rls_auto_enable() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.same_tenant(tid uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.set_pr_record_type_and_unit() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.set_tenant_id_from_jwt() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.set_tenant_id_from_profile() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.set_updated_at() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.sync_tenant_id_triggers() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.tenant_feature_on(flag text, fallback boolean) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.tenant_id() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.tenant_member_bookings_allowed(p_tenant_id uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.touch_member_intervention() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.touch_pilot_baseline() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.trg_maybe_activate_from_class() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.trg_maybe_activate_from_profile() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.update_post_stats() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.validate_intervention_event_tenant() FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.are_milestone_pushes_enabled(p_tenant_id uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.are_milestones_enabled(p_tenant_id uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.attach_set_tenant_id_trigger(p_table text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.check_class_count_milestone() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.class_active_occupancy(p_class_id uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_add_guest_to_class(p_class_id uuid, p_full_name text, p_whatsapp text, p_instagram text, p_guest_athlete_id uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_add_member_to_class(p_class_id uuid, p_member_id uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_get_roster(p_class_id uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_list_class_guests(p_class_id uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_list_recent_guests(p_limit integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_remove_guest_from_class(p_guest_booking_id uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_search_members(p_class_id uuid, p_query text, p_limit integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_update_booking_status(p_booking_id uuid, p_status text, p_override boolean) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_update_guest_booking_status(p_guest_booking_id uuid, p_status text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_tenant_checkin_code_row() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.current_tenant_id() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.current_user_role() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.enforce_post_likes_tenant() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.enqueue_waitlist_promotion_notification() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_milestone_thresholds(p_tenant_id uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_tenant_wod(p_tenant_id uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.handle_new_user() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.handle_post_like_change() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.insert_tenant_allowed(row_tenant_id uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_staff() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_tenant_admin_staff() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_tenant_staff() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.member_payment_status(p_tenant uuid, p_member uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.members_payment_status(p_member_ids uuid[]) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.overdue_members_today(p_tenant uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.prevent_staff_trial_readonly() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.profiles_guard_member_update() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.purge_profile_dependents() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rls_auto_enable() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.same_tenant(tid uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.set_pr_record_type_and_unit() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.set_tenant_id_from_jwt() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.set_tenant_id_from_profile() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.set_updated_at() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.sync_tenant_id_triggers() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.tenant_feature_on(flag text, fallback boolean) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.tenant_id() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.tenant_member_bookings_allowed(p_tenant_id uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.touch_member_intervention() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.touch_pilot_baseline() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.trg_maybe_activate_from_class() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.trg_maybe_activate_from_profile() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.update_post_stats() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.validate_intervention_event_tenant() TO authenticated, service_role;

-- DDL helpers (SECURITY INVOKER, never called by any client): service_role only.
REVOKE EXECUTE ON FUNCTION public.attach_set_tenant_id_trigger(text) FROM authenticated;
REVOKE EXECUTE ON FUNCTION public.sync_tenant_id_triggers() FROM authenticated;

-- Auth hook role fires handle_new_user from the auth.users trigger; keep it explicit and unambiguous.
GRANT EXECUTE ON FUNCTION public.handle_new_user() TO supabase_auth_admin;

-- 2. private helpers: only the SECURITY DEFINER wrappers (owner postgres) and service_role call these -----
REVOKE EXECUTE ON FUNCTION private.member_payment_status(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION private.caller_can_read_payment_status(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION private.read_overdue_settings(uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION private.class_booking_window_error(uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.member_payment_status(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.caller_can_read_payment_status(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.read_overdue_settings(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION private.class_booking_window_error(uuid, text) TO service_role;

-- 3. Table privileges: RLS stays the access control; remove privileges nothing legitimate uses ------------
REVOKE TRUNCATE, TRIGGER, REFERENCES ON ALL TABLES IN SCHEMA public FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public FROM anon;

-- 4. Pin search_path on the functions flagged by the linter (function_search_path_mutable) ----------------
ALTER FUNCTION public.get_tenant_wod(uuid) SET search_path = public, pg_temp;
ALTER FUNCTION public.tenant_id() SET search_path = public, pg_temp;
ALTER FUNCTION public.set_updated_at() SET search_path = public, pg_temp;
ALTER FUNCTION public.handle_post_like_change() SET search_path = public, pg_temp;
ALTER FUNCTION public.update_post_stats() SET search_path = public, pg_temp;
ALTER FUNCTION public.set_pr_record_type_and_unit() SET search_path = public, pg_temp;
ALTER FUNCTION public.attach_set_tenant_id_trigger(text) SET search_path = public, pg_temp;
ALTER FUNCTION public.sync_tenant_id_triggers() SET search_path = public, pg_temp;
ALTER FUNCTION private.add_calendar_months(date, integer) SET search_path = public, private, pg_temp;
ALTER FUNCTION private.next_monthly_renew_start(timestamp with time zone, text) SET search_path = public, private, pg_temp;

-- 5. handle_new_user: tenant only from app_metadata (server-set). Same body otherwise. ----------------------
CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  resolved_tenant_id uuid;
BEGIN
  -- app_metadata can only be written with the service role (admin API). user_metadata can be written
  -- by the user themselves at sign-up, so it must never decide which gym an account belongs to.
  resolved_tenant_id := NULLIF(new.raw_app_meta_data->>'tenant_id', '')::uuid;

  INSERT INTO public.profiles (
    id, full_name, avatar_url, role, tenant_id, is_solvent
  )
  VALUES (
    new.id,
    COALESCE(new.raw_user_meta_data->>'full_name', 'New Athlete'),
    new.raw_user_meta_data->>'avatar_url',
    'member',
    resolved_tenant_id,
    true
  )
  ON CONFLICT (id) DO UPDATE
  SET
    tenant_id = COALESCE(EXCLUDED.tenant_id, public.profiles.tenant_id),
    full_name = COALESCE(EXCLUDED.full_name, public.profiles.full_name);

  RETURN NEW;
END;
$function$;

-- 6. Safe defaults for objects created from now on (applies to objects created by the role running this) --
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM anon;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE INSERT, UPDATE, DELETE, TRUNCATE, TRIGGER, REFERENCES ON TABLES FROM anon;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE TRUNCATE, TRIGGER, REFERENCES ON TABLES FROM authenticated;
ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

COMMIT;
