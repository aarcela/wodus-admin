import { NextResponse } from 'next/server';
import { requireStaffApi } from '@/lib/require-staff-api';
import { supabaseAdmin } from '@/lib/supabase-admin';
import { fetchGymTimezone } from '@/lib/gym-timezone';
import { parseMemberPaymentStatus } from '@/lib/member-payment-status';
import { getGymDateFromIso, getGymDayRange } from '@/lib/utils/date';
import {
  MAX_SERIES_ATHLETES,
  classifySeriesGroup,
  isValidDateStr,
  matchSeriesClasses,
  maxSeriesUntil,
  normalizeWeekdays,
  seriesPlanWarning,
  type SeriesAthleteResult,
  type SeriesBookingResult,
  type SeriesClass,
  type SeriesPlan,
} from '@/lib/booking-series';

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function normalizeUserIds(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  const ids = value.filter((id): id is string => typeof id === 'string' && id.length > 0);
  return [...new Set(ids)];
}

const CLASS_COLUMNS = 'id, start_time, class_type, is_cancelled, max_capacity';
const PAGE = 1000;
const ID_CHUNK = 100;

function chunk<T>(items: T[], size = ID_CHUNK): T[][] {
  const out: T[][] = [];
  for (let i = 0; i < items.length; i += size) out.push(items.slice(i, i + size));
  return out;
}

async function loadAnchor(classId: string, tenantId: string): Promise<SeriesClass | null> {
  const { data, error } = await supabaseAdmin
    .from('classes')
    .select(CLASS_COLUMNS)
    .eq('id', classId)
    .eq('tenant_id', tenantId)
    .maybeSingle();
  if (error) throw error;
  return (data as SeriesClass | null) ?? null;
}

/** Same-type classes from the anchor to the end of `untilDate`, paged past the 1000-row cap. */
async function loadCandidates(anchor: SeriesClass, tenantId: string, untilDate: string, tz: string) {
  const { endUtc } = getGymDayRange(untilDate, tz);
  const rows: SeriesClass[] = [];
  for (let from = 0; ; from += PAGE) {
    const { data, error } = await supabaseAdmin
      .from('classes')
      .select(CLASS_COLUMNS)
      .eq('tenant_id', tenantId)
      .eq('class_type', anchor.class_type)
      .gte('start_time', anchor.start_time)
      .lte('start_time', endUtc)
      .order('start_time')
      .range(from, from + PAGE - 1);
    if (error) throw error;
    rows.push(...((data ?? []) as SeriesClass[]));
    if (!data || data.length < PAGE) break;
  }
  return rows;
}

/** Members + guests holding a spot (booked/attended), like `class_active_occupancy`. */
async function loadOccupancy(classIds: string[]) {
  const occupancy = new Map<string, number>();
  for (const ids of chunk(classIds)) {
    for (const table of ['bookings', 'guest_bookings'] as const) {
      for (let from = 0; ; from += PAGE) {
        const { data, error } = await supabaseAdmin
          .from(table)
          .select('class_id')
          .in('class_id', ids)
          .in('status', ['booked', 'attended'])
          .range(from, from + PAGE - 1);
        if (error) throw error;
        for (const row of data ?? []) {
          const id = (row as { class_id: string }).class_id;
          occupancy.set(id, (occupancy.get(id) ?? 0) + 1);
        }
        if (!data || data.length < PAGE) break;
      }
    }
  }
  return occupancy;
}

async function loadMember(userId: string, tenantId: string) {
  const { data, error } = await supabaseAdmin
    .from('profiles')
    .select('id, tenant_id, plan, plan_period_start, plan_usage_offset, plan_usage_offset_week_start')
    .eq('id', userId)
    .eq('tenant_id', tenantId)
    .maybeSingle();
  if (error) throw error;
  return data as {
    id: string;
    plan: string | null;
    plan_period_start: string | null;
    plan_usage_offset: number | null;
    plan_usage_offset_week_start: string | null;
  } | null;
}

async function loadPlan(planId: string | null, tenantId: string): Promise<SeriesPlan | null> {
  if (!planId) return null;
  const { data, error } = await supabaseAdmin
    .from('membership_plans')
    .select('limit_type, weekly_limit, session_limit, validity_days')
    .eq('id', planId)
    .eq('tenant_id', tenantId)
    .maybeSingle();
  if (error) throw error;
  return (data as SeriesPlan | null) ?? null;
}

/**
 * Whether the app would block this athlete's own bookings for an overdue membership
 * (`booking_blocked`, as in `book_class`). Staff only get a warning.
 */
async function loadBookingBlocked(userId: string, tenantId: string): Promise<boolean> {
  const { data, error } = await supabaseAdmin.rpc('member_payment_status', {
    p_tenant: tenantId,
    p_member: userId,
  });
  if (error) {
    console.error('Series booking payment status error:', error);
    return false;
  }
  return Boolean(parseMemberPaymentStatus(data)?.booking_blocked);
}

/** The athlete's class start times that count toward plan limits (everything but no_show). */
async function loadMemberBookingStarts(userId: string, tenantId: string, fromIso: string, toIso: string) {
  const starts: string[] = [];
  const bookedClassIds = new Set<string>();
  for (let from = 0; ; from += PAGE) {
    const { data, error } = await supabaseAdmin
      .from('bookings')
      .select('class_id, status, classes!inner(start_time, tenant_id)')
      .eq('user_id', userId)
      .eq('tenant_id', tenantId)
      .eq('classes.tenant_id', tenantId)
      .gte('classes.start_time', fromIso)
      .lte('classes.start_time', toIso)
      .range(from, from + PAGE - 1);
    if (error) throw error;
    for (const row of (data ?? []) as unknown as {
      class_id: string;
      status: string;
      classes: { start_time: string } | { start_time: string }[];
    }[]) {
      bookedClassIds.add(row.class_id);
      if (row.status === 'no_show') continue;
      const cls = Array.isArray(row.classes) ? row.classes[0] : row.classes;
      if (cls?.start_time) starts.push(cls.start_time);
    }
    if (!data || data.length < PAGE) break;
  }
  return { starts, bookedClassIds };
}

/** Preview (and optionally book) one or more athletes into every class of a series. */
export async function POST(request: Request) {
  const staffAuth = await requireStaffApi();
  if ('error' in staffAuth) return staffAuth.error;
  const tenantId = staffAuth.profile.tenant_id as string | null;
  if (!tenantId) return NextResponse.json({ error: 'Missing tenant context.' }, { status: 400 });

  try {
    const body = (await request.json().catch(() => ({}))) as Record<string, unknown>;
    const { classId, untilDate, commit } = body;
    const weekdays = normalizeWeekdays(body.weekdays);
    const userIds = normalizeUserIds(body.userIds);

    if (typeof classId !== 'string' || userIds.length === 0 || !isValidDateStr(untilDate) || weekdays.length === 0) {
      return NextResponse.json({ error: 'Missing required fields' }, { status: 400 });
    }
    if (!UUID_RE.test(classId) || !userIds.every((id) => UUID_RE.test(id))) {
      return NextResponse.json({ error: 'Invalid id' }, { status: 400 });
    }
    if (userIds.length > MAX_SERIES_ATHLETES) {
      return NextResponse.json({ error: 'Too many athletes' }, { status: 400 });
    }

    const [anchor, members, tz] = await Promise.all([
      loadAnchor(classId, tenantId),
      Promise.all(userIds.map((id) => loadMember(id, tenantId))),
      fetchGymTimezone(supabaseAdmin, tenantId),
    ]);
    if (!anchor) return NextResponse.json({ error: 'Class not found' }, { status: 404 });
    if (members.some((member) => !member)) {
      return NextResponse.json({ error: 'Athlete not found' }, { status: 404 });
    }

    const anchorDate = getGymDateFromIso(anchor.start_time, tz);
    if (untilDate < anchorDate || untilDate > maxSeriesUntil(anchorDate)) {
      return NextResponse.json({ error: 'Invalid end date' }, { status: 400 });
    }

    const candidates = await loadCandidates(anchor, tenantId, untilDate, tz);
    const series = matchSeriesClasses({ anchor, candidates, weekdays, untilDate, tz });
    const seriesIds = series.map((cls) => cls.id);
    // A cancelled selected class with nothing after it leaves an empty series.
    const seriesStart = series.length > 0 ? new Date(series[0].start_time).getTime() : new Date(anchor.start_time).getTime();
    const seriesEnd = series.length > 0 ? new Date(series[series.length - 1].start_time).getTime() : seriesStart;

    // Per athlete: plan, and existing bookings in a window a week past each end (full weeks
    // for weekly limits) that also covers the whole plan period (session packs).
    const day = 86_400_000;
    const [occupancy, athletes] = await Promise.all([
      loadOccupancy(seriesIds),
      Promise.all(
        (members as NonNullable<(typeof members)[number]>[]).map(async (member) => {
          const plan = await loadPlan(member.plan, tenantId);
          const periodStart = member.plan_period_start ? new Date(member.plan_period_start).getTime() : Date.now();
          const periodEnd = periodStart + (plan?.validity_days ?? 0) * day;
          const windowFrom = new Date(Math.min(seriesStart - 7 * day, periodStart)).toISOString();
          const windowTo = new Date(Math.max(seriesEnd + 7 * day, periodEnd)).toISOString();
          const [bookings, overdue] = await Promise.all([
            loadMemberBookingStarts(member.id, tenantId, windowFrom, windowTo),
            loadBookingBlocked(member.id, tenantId),
          ]);
          return { member, plan, periodEnd, bookings, overdue };
        }),
      ),
    ]);

    // Athletes are served in the order staff picked them when spots run out.
    const itemsByUser = classifySeriesGroup(
      series,
      occupancy,
      athletes.map(({ member, bookings }) => ({ userId: member.id, bookedClassIds: bookings.bookedClassIds })),
    );

    const results: SeriesAthleteResult[] = athletes.map(({ member, plan, periodEnd, bookings, overdue }) => {
      const items = itemsByUser.get(member.id) ?? [];
      return {
        userId: member.id,
        overdue,
        items,
        planWarning: seriesPlanWarning({
          plan,
          usage: member,
          existingStarts: bookings.starts,
          newStarts: items.filter((item) => item.status === 'book').map((item) => item.startTime),
          tz,
        }),
        // Last gym day of the current plan period, offered as an "until" shortcut.
        planPeriodEnd:
          member.plan_period_start && plan?.validity_days
            ? getGymDateFromIso(new Date(periodEnd - 1).toISOString(), tz)
            : null,
        booked: 0,
      };
    });

    const rows = results.flatMap((athlete) =>
      athlete.items
        .filter((item) => item.status === 'book')
        .map((item) => ({ class_id: item.classId, user_id: athlete.userId, status: 'booked', tenant_id: tenantId })),
    );

    if (commit !== true || rows.length === 0) {
      return NextResponse.json({ athletes: results, booked: 0 } satisfies SeriesBookingResult);
    }

    const { data: inserted, error: insertError } = await supabaseAdmin
      .from('bookings')
      .upsert(rows, { onConflict: 'user_id,class_id', ignoreDuplicates: true })
      .select('user_id, class_id');
    if (insertError) throw insertError;

    const bookedByUser = new Map<string, string[]>();
    for (const row of (inserted ?? []) as { user_id: string; class_id: string }[]) {
      bookedByUser.set(row.user_id, [...(bookedByUser.get(row.user_id) ?? []), row.class_id]);
    }

    // Mirrors book_class: a booking ends that athlete's active waitlist spot for the class.
    const now = new Date().toISOString();
    await Promise.all(
      [...bookedByUser].map(async ([userId, classIds]) => {
        const { error } = await supabaseAdmin
          .from('class_waitlist')
          .update({ status: 'promoted', promoted_at: now, status_reason: null, updated_at: now })
          .eq('tenant_id', tenantId)
          .eq('user_id', userId)
          .eq('status', 'active')
          .in('class_id', classIds);
        if (error) console.error('Series booking waitlist cleanup error:', error);
      }),
    );

    for (const athlete of results) athlete.booked = bookedByUser.get(athlete.userId)?.length ?? 0;
    return NextResponse.json({
      athletes: results,
      booked: (inserted ?? []).length,
    } satisfies SeriesBookingResult);
  } catch (error: unknown) {
    console.error('Series Booking Error:', error);
    return NextResponse.json({ error: 'Internal Server Error' }, { status: 500 });
  }
}

/** Preview (and optionally remove) an athlete's booking and the following ones in its series. */
export async function DELETE(request: Request) {
  const staffAuth = await requireStaffApi();
  if ('error' in staffAuth) return staffAuth.error;
  const tenantId = staffAuth.profile.tenant_id as string | null;
  if (!tenantId) return NextResponse.json({ error: 'Missing tenant context.' }, { status: 400 });

  try {
    const body = await request.json().catch(() => ({}));
    const { bookingId, commit } = body as Record<string, unknown>;
    const weekdays = normalizeWeekdays((body as Record<string, unknown>).weekdays);
    if (typeof bookingId !== 'string' || weekdays.length === 0) {
      return NextResponse.json({ error: 'Missing required fields' }, { status: 400 });
    }
    if (!UUID_RE.test(bookingId)) {
      return NextResponse.json({ error: 'Invalid booking id' }, { status: 400 });
    }

    const { data: booking, error: bookingError } = await supabaseAdmin
      .from('bookings')
      .select('id, user_id, class_id, status')
      .eq('id', bookingId)
      .eq('tenant_id', tenantId)
      .maybeSingle();
    if (bookingError) throw bookingError;
    if (!booking) return NextResponse.json({ error: 'Booking not found' }, { status: 404 });

    const [anchor, tz] = await Promise.all([
      loadAnchor(booking.class_id as string, tenantId),
      fetchGymTimezone(supabaseAdmin, tenantId),
    ]);
    if (!anchor) return NextResponse.json({ error: 'Class not found' }, { status: 404 });

    const untilDate = maxSeriesUntil(getGymDateFromIso(anchor.start_time, tz));
    const candidates = await loadCandidates(anchor, tenantId, untilDate, tz);
    const series = matchSeriesClasses({ anchor, candidates, weekdays, untilDate, tz });
    const startById = new Map(series.map((cls) => [cls.id, cls.start_time]));

    // Only "booked" spots go; attended / no-show history stays, the anchor included.
    const removable: { bookingId: string; classId: string; startTime: string }[] = [];
    if (booking.status === 'booked') {
      removable.push({ bookingId: booking.id as string, classId: anchor.id, startTime: anchor.start_time });
    }
    const laterIds = series.map((cls) => cls.id).filter((id) => id !== anchor.id);
    for (const ids of chunk(laterIds)) {
      const { data, error } = await supabaseAdmin
        .from('bookings')
        .select('id, class_id')
        .eq('tenant_id', tenantId)
        .eq('user_id', booking.user_id)
        .eq('status', 'booked')
        .in('class_id', ids);
      if (error) throw error;
      for (const row of (data ?? []) as { id: string; class_id: string }[]) {
        removable.push({ bookingId: row.id, classId: row.class_id, startTime: startById.get(row.class_id) ?? '' });
      }
    }
    removable.sort((a, b) => a.startTime.localeCompare(b.startTime));

    if (commit !== true) return NextResponse.json({ items: removable, removed: 0 });

    let removed = 0;
    for (const ids of chunk(removable.map((row) => row.bookingId))) {
      const { data, error } = await supabaseAdmin
        .from('bookings')
        .delete()
        .eq('tenant_id', tenantId)
        .eq('status', 'booked')
        .in('id', ids)
        .select('id');
      if (error) throw error;
      removed += data?.length ?? 0;
    }

    return NextResponse.json({ items: removable, removed });
  } catch (error: unknown) {
    console.error('Series Booking Delete Error:', error);
    return NextResponse.json({ error: 'Internal Server Error' }, { status: 500 });
  }
}
