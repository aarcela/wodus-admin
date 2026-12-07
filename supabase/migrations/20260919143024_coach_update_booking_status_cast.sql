-- Pulled from production supabase_migrations.schema_migrations (version 20260919143024, name coach_update_booking_status_cast).
-- Already applied on production; kept here so repo and prod history agree. Do not re-apply.

CREATE OR REPLACE FUNCTION public.coach_update_booking_status(p_booking_id uuid, p_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, pg_temp
AS $$
DECLARE
  v_class_id uuid;
BEGIN
  IF p_status NOT IN ('booked', 'attended', 'no_show') THEN
    RAISE EXCEPTION 'Invalid status';
  END IF;

  SELECT class_id INTO v_class_id FROM public.bookings WHERE id = p_booking_id;
  IF v_class_id IS NULL THEN
    RAISE EXCEPTION 'Booking not found';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.classes c
    WHERE c.id = v_class_id
      AND c.coach_id = auth.uid()
      AND EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = auth.uid() AND p.role = 'coach')
  ) THEN
    RAISE EXCEPTION 'Not authorized for this booking';
  END IF;

  UPDATE public.bookings SET status = p_status::attendance_status WHERE id = p_booking_id;
END;
$$;
