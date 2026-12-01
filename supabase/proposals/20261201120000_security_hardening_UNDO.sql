-- UNDO for 20261201120000_security_hardening.sql (restores the previous grants exactly as they were on 2026-12-01).
-- Run by hand in the Supabase SQL editor only if the hardening migration causes a problem.
BEGIN;

-- 1. functions in public: back to the exact previous ACLs (PUBLIC only where it was granted before)
GRANT EXECUTE ON FUNCTION public.are_milestone_pushes_enabled(p_tenant_id uuid) TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.are_milestones_enabled(p_tenant_id uuid) TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.attach_set_tenant_id_trigger(p_table text) TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.check_class_count_milestone() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.class_active_occupancy(p_class_id uuid) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_add_guest_to_class(p_class_id uuid, p_full_name text, p_whatsapp text, p_instagram text, p_guest_athlete_id uuid) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_add_member_to_class(p_class_id uuid, p_member_id uuid) TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_get_roster(p_class_id uuid) TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_list_class_guests(p_class_id uuid) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_list_recent_guests(p_limit integer) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_remove_guest_from_class(p_guest_booking_id uuid) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_search_members(p_class_id uuid, p_query text, p_limit integer) TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_update_booking_status(p_booking_id uuid, p_status text, p_override boolean) TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.coach_update_guest_booking_status(p_guest_booking_id uuid, p_status text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_tenant_checkin_code_row() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.current_tenant_id() TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.current_user_role() TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.enforce_post_likes_tenant() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.enqueue_waitlist_promotion_notification() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_milestone_thresholds(p_tenant_id uuid) TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_tenant_wod(p_tenant_id uuid) TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.handle_new_user() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.handle_post_like_change() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.insert_tenant_allowed(row_tenant_id uuid) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_staff() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_tenant_admin_staff() TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_tenant_staff() TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.member_payment_status(p_tenant uuid, p_member uuid) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.members_payment_status(p_member_ids uuid[]) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.overdue_members_today(p_tenant uuid) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.prevent_staff_trial_readonly() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.profiles_guard_member_update() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.purge_profile_dependents() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rls_auto_enable() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.same_tenant(tid uuid) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.set_pr_record_type_and_unit() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.set_tenant_id_from_jwt() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.set_tenant_id_from_profile() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.set_updated_at() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.sync_tenant_id_triggers() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.tenant_feature_on(flag text, fallback boolean) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.tenant_id() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.tenant_member_bookings_allowed(p_tenant_id uuid) TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.touch_member_intervention() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.touch_pilot_baseline() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.trg_maybe_activate_from_class() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.trg_maybe_activate_from_profile() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.update_post_stats() TO PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.validate_intervention_event_tenant() TO PUBLIC, anon, authenticated, service_role;

-- 2. private helpers: back to the default (PUBLIC can execute)
GRANT EXECUTE ON FUNCTION private.member_payment_status(uuid, uuid) TO PUBLIC;
GRANT EXECUTE ON FUNCTION private.caller_can_read_payment_status(uuid, uuid) TO PUBLIC;
GRANT EXECUTE ON FUNCTION private.read_overdue_settings(uuid) TO PUBLIC;
GRANT EXECUTE ON FUNCTION private.class_booking_window_error(uuid, text) TO PUBLIC;

-- 3. table privileges (Supabase default: everything for anon and authenticated)
GRANT ALL ON ALL TABLES IN SCHEMA public TO anon, authenticated;

-- 4. search_path pins removed
ALTER FUNCTION public.get_tenant_wod(uuid) RESET search_path;
ALTER FUNCTION public.tenant_id() RESET search_path;
ALTER FUNCTION public.set_updated_at() RESET search_path;
ALTER FUNCTION public.handle_post_like_change() RESET search_path;
ALTER FUNCTION public.update_post_stats() RESET search_path;
ALTER FUNCTION public.set_pr_record_type_and_unit() RESET search_path;
ALTER FUNCTION public.attach_set_tenant_id_trigger(text) RESET search_path;
ALTER FUNCTION public.sync_tenant_id_triggers() RESET search_path;
ALTER FUNCTION private.add_calendar_months(date, integer) RESET search_path;
ALTER FUNCTION private.next_monthly_renew_start(timestamp with time zone, text) RESET search_path;

-- 5. handle_new_user: previous body (also accepts tenant_id from user_metadata)
CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  resolved_tenant_id uuid;
BEGIN
  resolved_tenant_id := COALESCE(
    NULLIF(new.raw_app_meta_data->>'tenant_id', '')::uuid,
    NULLIF(new.raw_user_meta_data->>'tenant_id', '')::uuid
  );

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

-- 6. default privileges back to Supabase defaults
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE ON FUNCTIONS TO anon;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated;
ALTER DEFAULT PRIVILEGES GRANT EXECUTE ON FUNCTIONS TO PUBLIC;

COMMIT;
