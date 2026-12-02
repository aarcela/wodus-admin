-- Waitlist join: count taken seats the way book_class does (members + guests).
--
-- Bug: private.join_class_waitlist decided "is there a free seat?" with count(*) over public.bookings only.
-- Guest bookings were ignored (and no_show rows were counted). When guests held the remaining seats, a member who
-- joined the waitlist was booked straight in and the class ended up over capacity.
-- Fix: use public.class_active_occupancy(), as private.book_class and private.promote_class_waitlist already do.
--
-- The logic lives in private.join_class_waitlist. public.join_class_waitlist(uuid) is a thin SECURITY DEFINER wrapper
-- (SELECT private.join_class_waitlist(class_row_id)) and does not change.
-- CREATE OR REPLACE keeps the existing owner and EXECUTE grants (private: authenticated, postgres; public: authenticated,
-- service_role, postgres). Signature, SECURITY DEFINER and search_path are identical to production on 2026-11-30.
-- Only the one occupancy statement changed.

CREATE OR REPLACE FUNCTION private.join_class_waitlist(class_row_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE
  target_class record;
  existing_entry record;
  booking_error text;
  window_error text;
  current_occupancy integer;
  new_entry_id uuid;
  queue_position integer;
  pay jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN json_build_object('status', 'error', 'message', 'Authentication required.');
  END IF;

  SELECT id, tenant_id, max_capacity
  INTO target_class
  FROM public.classes
  WHERE id = class_row_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN json_build_object('status', 'error', 'message', 'Class not found.');
  END IF;

  window_error := private.class_booking_window_error(class_row_id, 'book');
  IF window_error IS NOT NULL THEN
    RETURN json_build_object('status', 'error', 'message', window_error);
  END IF;

  PERFORM 1 FROM public.profiles WHERE id = auth.uid() FOR UPDATE;
  pay := private.member_payment_status(target_class.tenant_id, auth.uid());
  IF COALESCE((pay ->> 'booking_blocked')::boolean, false) THEN
    RETURN json_build_object(
      'status', 'error',
      'code', 'blocked_overdue',
      'message', 'Membership overdue. Please pay to book.',
      'payment_status', pay
    );
  END IF;

  booking_error := private.capacity_booking_error(auth.uid(), class_row_id);
  IF booking_error IS NOT NULL THEN
    RETURN json_build_object('status', 'error', 'message', booking_error, 'payment_status', pay);
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.bookings
    WHERE class_id = class_row_id AND user_id = auth.uid()
  ) THEN
    RETURN json_build_object('status', 'error', 'message', 'Already booked.', 'payment_status', pay);
  END IF;

  SELECT id, joined_at INTO existing_entry
  FROM public.class_waitlist
  WHERE class_id = class_row_id AND user_id = auth.uid() AND status = 'active';
  IF FOUND THEN
    SELECT count(*) INTO queue_position
    FROM public.class_waitlist w
    WHERE w.class_id = class_row_id AND w.status = 'active'
      AND (w.joined_at, w.id) <= (existing_entry.joined_at, existing_entry.id);
    RETURN json_build_object(
      'status', 'success', 'action', 'waitlisted',
      'message', 'You are already on the waitlist.', 'position', queue_position,
      'payment_status', pay
    );
  END IF;

  -- Same seat count as book_class and promote_class_waitlist: member bookings plus guests
  -- (booked or attended). It used to be count(*) over bookings only, which ignored guests.
  current_occupancy := public.class_active_occupancy(class_row_id);
  IF current_occupancy < target_class.max_capacity THEN
    PERFORM private.initialize_plan_period(auth.uid());
    INSERT INTO public.bookings (user_id, class_id, tenant_id)
    VALUES (auth.uid(), class_row_id, target_class.tenant_id);
    RETURN json_build_object(
      'status', 'success', 'action', 'booked',
      'message', 'A spot opened and you were booked.',
      'payment_status', pay
    );
  END IF;

  INSERT INTO public.class_waitlist (tenant_id, class_id, user_id)
  VALUES (target_class.tenant_id, class_row_id, auth.uid())
  RETURNING id INTO new_entry_id;

  SELECT count(*) INTO queue_position
  FROM public.class_waitlist w
  WHERE w.class_id = class_row_id AND w.status = 'active'
    AND (w.joined_at, w.id) <= (
      SELECT joined_at, id FROM public.class_waitlist WHERE id = new_entry_id
    );

  RETURN json_build_object(
    'status', 'success', 'action', 'waitlisted',
    'message', 'Added to the waitlist.', 'position', queue_position,
    'payment_status', pay
  );
EXCEPTION WHEN unique_violation THEN
  RETURN json_build_object('status', 'error', 'message', 'You are already on the waitlist.', 'payment_status', pay);
END;
$function$;

-- ---------------------------------------------------------------------------
-- UNDO (restores the function exactly as it is in production on 2026-11-30). Run only if this change must be reverted.
-- ---------------------------------------------------------------------------
-- CREATE OR REPLACE FUNCTION private.join_class_waitlist(class_row_id uuid)
--  RETURNS json
--  LANGUAGE plpgsql
--  SECURITY DEFINER
--  SET search_path TO 'public', 'private', 'pg_temp'
-- AS $function$
-- DECLARE
--   target_class record;
--   existing_entry record;
--   booking_error text;
--   window_error text;
--   current_occupancy integer;
--   new_entry_id uuid;
--   queue_position integer;
--   pay jsonb;
-- BEGIN
--   IF auth.uid() IS NULL THEN
--     RETURN json_build_object('status', 'error', 'message', 'Authentication required.');
--   END IF;
--
--   SELECT id, tenant_id, max_capacity
--   INTO target_class
--   FROM public.classes
--   WHERE id = class_row_id
--   FOR UPDATE;
--   IF NOT FOUND THEN
--     RETURN json_build_object('status', 'error', 'message', 'Class not found.');
--   END IF;
--
--   window_error := private.class_booking_window_error(class_row_id, 'book');
--   IF window_error IS NOT NULL THEN
--     RETURN json_build_object('status', 'error', 'message', window_error);
--   END IF;
--
--   PERFORM 1 FROM public.profiles WHERE id = auth.uid() FOR UPDATE;
--   pay := private.member_payment_status(target_class.tenant_id, auth.uid());
--   IF COALESCE((pay ->> 'booking_blocked')::boolean, false) THEN
--     RETURN json_build_object(
--       'status', 'error',
--       'code', 'blocked_overdue',
--       'message', 'Membership overdue. Please pay to book.',
--       'payment_status', pay
--     );
--   END IF;
--
--   booking_error := private.capacity_booking_error(auth.uid(), class_row_id);
--   IF booking_error IS NOT NULL THEN
--     RETURN json_build_object('status', 'error', 'message', booking_error, 'payment_status', pay);
--   END IF;
--   IF EXISTS (
--     SELECT 1 FROM public.bookings
--     WHERE class_id = class_row_id AND user_id = auth.uid()
--   ) THEN
--     RETURN json_build_object('status', 'error', 'message', 'Already booked.', 'payment_status', pay);
--   END IF;
--
--   SELECT id, joined_at INTO existing_entry
--   FROM public.class_waitlist
--   WHERE class_id = class_row_id AND user_id = auth.uid() AND status = 'active';
--   IF FOUND THEN
--     SELECT count(*) INTO queue_position
--     FROM public.class_waitlist w
--     WHERE w.class_id = class_row_id AND w.status = 'active'
--       AND (w.joined_at, w.id) <= (existing_entry.joined_at, existing_entry.id);
--     RETURN json_build_object(
--       'status', 'success', 'action', 'waitlisted',
--       'message', 'You are already on the waitlist.', 'position', queue_position,
--       'payment_status', pay
--     );
--   END IF;
--
--   SELECT count(*) INTO current_occupancy
--   FROM public.bookings WHERE class_id = class_row_id;
--   IF current_occupancy < target_class.max_capacity THEN
--     PERFORM private.initialize_plan_period(auth.uid());
--     INSERT INTO public.bookings (user_id, class_id, tenant_id)
--     VALUES (auth.uid(), class_row_id, target_class.tenant_id);
--     RETURN json_build_object(
--       'status', 'success', 'action', 'booked',
--       'message', 'A spot opened and you were booked.',
--       'payment_status', pay
--     );
--   END IF;
--
--   INSERT INTO public.class_waitlist (tenant_id, class_id, user_id)
--   VALUES (target_class.tenant_id, class_row_id, auth.uid())
--   RETURNING id INTO new_entry_id;
--
--   SELECT count(*) INTO queue_position
--   FROM public.class_waitlist w
--   WHERE w.class_id = class_row_id AND w.status = 'active'
--     AND (w.joined_at, w.id) <= (
--       SELECT joined_at, id FROM public.class_waitlist WHERE id = new_entry_id
--     );
--
--   RETURN json_build_object(
--     'status', 'success', 'action', 'waitlisted',
--     'message', 'Added to the waitlist.', 'position', queue_position,
--     'payment_status', pay
--   );
-- EXCEPTION WHEN unique_violation THEN
--   RETURN json_build_object('status', 'error', 'message', 'You are already on the waitlist.', 'payment_status', pay);
-- END;
-- $function$;
