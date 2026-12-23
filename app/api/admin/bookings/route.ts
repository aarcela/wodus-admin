import { NextResponse } from 'next/server';
import { requireStaffApi } from '@/lib/require-staff-api';
import { supabaseAdmin } from '@/lib/supabase-admin';

// Every handler below calls requireStaffApi() WITHOUT { write: true }: the trial
// write-lock is skipped on purpose. Andres decided (2026-11-30) that gyms whose trial
// expired keep bookings (attendance, adding/removing athletes) working until the gym is
// deactivated. These routes write with the service role, so the DB trigger
// prevent_staff_trial_readonly does not block them either.
export async function PATCH(request: Request) {
  const staffAuth = await requireStaffApi();
  if ('error' in staffAuth) return staffAuth.error;

  try {
    const body = await request.json();
    const { bookingId, status, override } = body;
    const staffTenantId = staffAuth.profile.tenant_id as string | null;
    const staffId = staffAuth.user.id;

    if (!bookingId || !status) {
      return NextResponse.json(
        { error: 'Missing required fields' },
        { status: 400 }
      );
    }

    if (!staffTenantId) {
      return NextResponse.json(
        { error: 'Missing tenant context.' },
        { status: 400 }
      );
    }

    const { data: booking, error: bookingError } = await supabaseAdmin
      .from('bookings')
      .select('id, user_id, tenant_id, status')
      .eq('id', bookingId)
      .maybeSingle();

    if (bookingError) throw bookingError;
    if (!booking || booking.tenant_id !== staffTenantId) {
      return NextResponse.json({ error: 'Booking not found' }, { status: 404 });
    }

    if (status === 'attended' && booking.status !== 'attended') {
      const { data: pay, error: payError } = await supabaseAdmin.rpc('member_payment_status', {
        p_tenant: staffTenantId,
        p_member: booking.user_id,
      });
      if (payError) throw payError;
      const blocked = Boolean((pay as { checkin_blocked?: boolean } | null)?.checkin_blocked);
      if (blocked && !override) {
        return NextResponse.json(
          { error: 'Membership overdue.', code: 'blocked_overdue', payment_status: pay },
          { status: 409 }
        );
      }
      if (blocked && override) {
        const { error: overrideError } = await supabaseAdmin.from('checkin_overrides').insert({
          tenant_id: staffTenantId,
          booking_id: booking.id,
          member_id: booking.user_id,
          staff_id: staffId,
        });
        if (overrideError) throw overrideError;
      }
    }

    const { error } = await supabaseAdmin
      .from('bookings')
      .update({ status })
      .eq('id', bookingId)
      .eq('tenant_id', staffTenantId);

    if (error) throw error;

    return NextResponse.json({ success: true });
  } catch (error: unknown) {
    console.error('Update Booking Error:', error);
    const errorMessage = error instanceof Error ? error.message : 'Internal Server Error';
    return NextResponse.json(
      { error: errorMessage },
      { status: 500 }
    );
  }
}

export async function POST(request: Request) {
  const staffAuth = await requireStaffApi();
  if ('error' in staffAuth) return staffAuth.error;

  try {
    const body = await request.json();
    const { classId, userId } = body;
    const staffTenantId = staffAuth.profile.tenant_id as string | null;

    if (!classId || !userId) {
      return NextResponse.json(
        { error: 'Missing required fields' },
        { status: 400 }
      );
    }

    if (!staffTenantId) {
      return NextResponse.json(
        { error: 'Missing tenant context.' },
        { status: 400 }
      );
    }

    const { data: existing } = await supabaseAdmin
      .from('bookings')
      .select('id')
      .eq('class_id', classId)
      .eq('user_id', userId)
      .maybeSingle();

    if (existing) {
      return NextResponse.json(
        { error: 'Athlete is already booked for this class' },
        { status: 409 }
      );
    }

    const { data: classData, error: classError } = await supabaseAdmin
      .from('classes')
      .select('max_capacity, tenant_id')
      .eq('id', classId)
      .single();

    if (classError || !classData) {
      return NextResponse.json({ error: 'Class not found' }, { status: 404 });
    }

    const classTenantId = (classData as { tenant_id?: string | null }).tenant_id ?? null;
    if (classTenantId !== staffTenantId) {
      return NextResponse.json({ error: 'Class not found' }, { status: 404 });
    }

    const { data: athleteProfile } = await supabaseAdmin
      .from('profiles')
      .select('tenant_id')
      .eq('id', userId)
      .maybeSingle();

    if (!athleteProfile || athleteProfile.tenant_id !== staffTenantId) {
      return NextResponse.json({ error: 'Athlete not found' }, { status: 404 });
    }

    const { data: occupancy, error: occError } = await supabaseAdmin.rpc(
      'class_active_occupancy',
      { p_class_id: classId },
    );
    if (occError) {
      // Fallback if RPC not yet migrated: member bookings only.
      const { count: bookingCount } = await supabaseAdmin
        .from('bookings')
        .select('id', { count: 'exact', head: true })
        .eq('class_id', classId)
        .in('status', ['booked', 'attended']);
      if ((bookingCount ?? 0) >= classData.max_capacity) {
        return NextResponse.json(
          { error: 'Class is at full capacity' },
          { status: 409 }
        );
      }
    } else if ((occupancy as number) >= classData.max_capacity) {
      return NextResponse.json(
        { error: 'Class is at full capacity' },
        { status: 409 }
      );
    }

    const { data: booking, error } = await supabaseAdmin
      .from('bookings')
      .insert({
        class_id: classId,
        user_id: userId,
        status: 'booked',
        tenant_id: staffTenantId,
      })
      .select(`
        id, status, tenant_id,
        profiles:user_id (id, full_name, avatar_url)
      `)
      .single();

    if (error) throw error;

    const bookingTenantId = (booking as { tenant_id?: string | null }).tenant_id ?? null;
    if (!bookingTenantId) {
      throw new Error('Booking tenant_id was not set correctly.');
    }

    // Mirrors book_class: a booking ends that athlete's active waitlist spot for the class.
    const now = new Date().toISOString();
    const { error: waitlistError } = await supabaseAdmin
      .from('class_waitlist')
      .update({ status: 'promoted', promoted_at: now, status_reason: null, updated_at: now })
      .eq('tenant_id', staffTenantId)
      .eq('class_id', classId)
      .eq('user_id', userId)
      .eq('status', 'active');
    if (waitlistError) console.error('Admin booking waitlist cleanup error:', waitlistError);

    const profile = Array.isArray(booking.profiles) ? booking.profiles[0] : booking.profiles;

    return NextResponse.json({
      booking: {
        id: booking.id,
        status: booking.status,
        profiles: profile,
      },
    });
  } catch (error: unknown) {
    console.error('Create Booking Error:', error);
    const errorMessage = error instanceof Error ? error.message : 'Internal Server Error';
    return NextResponse.json(
      { error: errorMessage },
      { status: 500 }
    );
  }
}

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export async function DELETE(request: Request) {
  const staffAuth = await requireStaffApi();
  if ('error' in staffAuth) return staffAuth.error;
  // Same tenant resolution as PATCH / POST above: the caller's own gym.
  const staffTenantId = staffAuth.profile.tenant_id as string | null;

  try {
    const body = await request.json();
    const { bookingId } = body;

    if (!bookingId) {
      return NextResponse.json(
        { error: 'Missing required fields' },
        { status: 400 }
      );
    }

    if (typeof bookingId !== 'string' || !UUID_RE.test(bookingId)) {
      return NextResponse.json({ error: 'Invalid booking id' }, { status: 400 });
    }

    if (!staffTenantId) {
      return NextResponse.json(
        { error: 'Missing tenant context.' },
        { status: 400 }
      );
    }

    // Service role bypasses RLS, so scope the delete to the caller's gym here.
    const { data, error } = await supabaseAdmin
      .from('bookings')
      .delete()
      .eq('id', bookingId)
      .eq('tenant_id', staffTenantId)
      .select('id');

    if (error) throw error;
    if (!data || data.length === 0) {
      return NextResponse.json({ error: 'Booking not found' }, { status: 404 });
    }

    return NextResponse.json({ success: true });
  } catch (error: unknown) {
    console.error('Delete Booking Error:', error);
    const errorMessage = error instanceof Error ? error.message : 'Internal Server Error';
    return NextResponse.json(
      { error: errorMessage },
      { status: 500 }
    );
  }
}
