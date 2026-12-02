import { supabase } from '../supabase';
import { parseMemberPaymentStatus } from '../member-payment-status';
import { ClassSession, Booking, BookingStatus, CapacityInsight, WaitlistEntry } from '../types/gym';
import { getGymDayRange, getGymDate, getGymTimeLabel } from '../utils/date';
import { DEFAULT_GYM_TIMEZONE } from '../gym-timezone';
import type { SeriesBookingResult } from '../booking-series';

export type ClassUpdateFields = {
  coach_id?: string | null;
  class_type?: string;
  max_capacity?: number;
  start_time?: string;
  end_time?: string;
};

const classSelect = `
  *,
  coach:profiles(full_name),
  bookings:bookings(status),
  guest_bookings:guest_bookings(status),
  waitlist:class_waitlist(status)
`;

function occupancyCount(
  rows: { status?: string; count?: number }[] | undefined,
  statuses: string[],
) {
  if (!rows?.length) return 0;
  if (typeof rows[0].status === 'string') {
    return rows.filter((row) => statuses.includes(row.status || '')).length;
  }
  return rows[0].count ?? 0;
}

function mapClassOccupancy(rows: unknown[] | null): ClassSession[] {
  return (rows ?? []).map((item) => {
    const row = item as ClassSession & {
      bookings?: { status?: string; count?: number }[];
      guest_bookings?: { status?: string; count?: number }[];
      waitlist?: { status?: string; count?: number }[];
    };
    const memberCount = occupancyCount(row.bookings, ['booked', 'attended']);
    const guestCount = occupancyCount(row.guest_bookings, ['booked', 'attended']);
    return {
      ...row,
      bookings: [{ count: memberCount + guestCount }],
      waitlist: [{ count: occupancyCount(row.waitlist, ['active']) }],
    };
  }) as ClassSession[];
}

export const classService = {
  /**
   * Fetches classes for a specific date (YYYY-MM-DD)
   */
  async getClassesByDate(dateStr: string, tz: string = DEFAULT_GYM_TIMEZONE): Promise<ClassSession[]> {
    const { startUtc, endUtc } = getGymDayRange(dateStr, tz);
    
    const { data, error } = await supabase
      .from('classes')
      .select(classSelect)
      .gte('start_time', startUtc)
      .lte('start_time', endUtc)
      .order('start_time', { ascending: true });

    if (error) throw error;
    return mapClassOccupancy(data);
  },

  /**
   * Fetches upcoming classes (from the start of today in the gym's timezone onwards)
   */
  async getUpcomingClasses(tz: string = DEFAULT_GYM_TIMEZONE): Promise<ClassSession[]> {
    const { startUtc } = getGymDayRange(getGymDate(new Date(), tz), tz);
    
    const { data, error } = await supabase
      .from('classes')
      .select(classSelect)
      .gte('start_time', startUtc)
      .order('start_time', { ascending: true });

    if (error) throw error;
    return mapClassOccupancy(data);
  },

  async getClassesByRange(startUtc: string, endUtc: string): Promise<ClassSession[]> {
    const { data, error } = await supabase
      .from('classes')
      .select(classSelect)
      .gte('start_time', startUtc)
      .lte('start_time', endUtc)
      .order('start_time', { ascending: true });

    if (error) throw error;
    return mapClassOccupancy(data);
  },

  async updateClass(id: string, updates: ClassUpdateFields): Promise<void> {
    const { error } = await supabase.from('classes').update(updates).eq('id', id);
    if (error) throw error;
  },

  async bulkUpdateClasses(ids: string[], updates: ClassUpdateFields): Promise<void> {
    if (ids.length === 0) return;
    const { error } = await supabase.from('classes').update(updates).in('id', ids);
    if (error) throw error;
  },

  /**
   * Fetches the roster (bookings) for a specific class
   */
  async getRoster(classId: string): Promise<Booking[]> {
    const { data, error } = await supabase
      .from('bookings')
      .select(`
        id, status,
        profiles:user_id (id, full_name, avatar_url)
      `)
      .eq('class_id', classId);

    if (error) throw error;

    const rows = (data || []).map((item) => ({
      id: item.id,
      status: item.status as BookingStatus,
      profiles: Array.isArray(item.profiles) ? item.profiles[0] : item.profiles,
      payment: null as Booking['payment'],
    }));

    const memberIds = rows.map((row) => row.profiles?.id).filter(Boolean) as string[];
    if (memberIds.length === 0) return rows;

    const { data: payments, error: payError } = await supabase.rpc('members_payment_status', {
      p_member_ids: memberIds,
    });
    if (payError) {
      console.error('members_payment_status', payError);
      return rows;
    }

    const byMember = new Map<string, Booking['payment']>();
    for (const row of payments || []) {
      const parsed = parseMemberPaymentStatus(row.payment);
      if (parsed && row.member_id) byMember.set(row.member_id, parsed);
    }

    return rows.map((row) => ({
      ...row,
      payment: byMember.get(row.profiles.id) ?? null,
    }));
  },

  async getWaitlist(classId: string): Promise<WaitlistEntry[]> {
    const { data, error } = await supabase
      .from('class_waitlist')
      .select(`
        id, joined_at, status,
        profiles:user_id (id, full_name, avatar_url)
      `)
      .eq('class_id', classId)
      .eq('status', 'active')
      .order('joined_at', { ascending: true });

    if (error) throw error;
    return (data || []).map((item) => ({
      id: item.id,
      joined_at: item.joined_at,
      status: item.status,
      profiles: Array.isArray(item.profiles) ? item.profiles[0] : item.profiles,
    }));
  },

  async getCapacityInsights(tz: string = DEFAULT_GYM_TIMEZONE): Promise<CapacityInsight[]> {
    const now = new Date();
    const start = new Date(now.getTime() - 30 * 24 * 60 * 60 * 1000);
    const [classesResult, profilesResult, plansResult, ratesResult] =
      await Promise.all([
        supabase
          .from('classes')
          .select(
            'id, start_time, class_type, max_capacity, coach_id, bookings:bookings(status, user_id)'
          )
          .gte('start_time', start.toISOString())
          .lt('start_time', now.toISOString())
          .eq('is_cancelled', false),
        supabase
          .from('profiles')
          .select('id, plan, salary_tier_id'),
        supabase
          .from('membership_plans')
          .select('id, price_usd'),
        supabase
          .from('coach_salary_tier_rates')
          .select('tier_id, class_type, rate_usd'),
      ]);

    const firstError =
      classesResult.error ||
      profilesResult.error ||
      plansResult.error ||
      ratesResult.error;
    if (firstError) throw firstError;

    const data = classesResult.data || [];
    const profiles = new Map(
      (profilesResult.data || []).map((profile) => [profile.id, profile])
    );
    const planPrices = new Map(
      (plansResult.data || []).map((plan) => [
        plan.id,
        Number(plan.price_usd || 0),
      ])
    );
    const coachRates = new Map(
      (ratesResult.data || []).map((rate) => [
        `${rate.tier_id}:${rate.class_type}`,
        Number(rate.rate_usd || 0),
      ])
    );
    const attendedVisits = new Map<string, number>();
    for (const cls of data) {
      for (const booking of cls.bookings || []) {
        if (booking.status === 'attended') {
          attendedVisits.set(
            booking.user_id,
            (attendedVisits.get(booking.user_id) || 0) + 1
          );
        }
      }
    }

    const slots = new Map<
      string,
      {
        booked: number;
        capacity: number;
        classes: number;
        attributedRevenue: number;
        coachCost: number;
      }
    >();
    const types = new Map<string, { noShows: number; bookings: number }>();

    for (const cls of data) {
      const slot = getGymTimeLabel(cls.start_time, tz);
      const bookings = cls.bookings || [];
      const slotData = slots.get(slot) || {
        booked: 0,
        capacity: 0,
        classes: 0,
        attributedRevenue: 0,
        coachCost: 0,
      };
      slotData.booked += bookings.filter(
        (booking) => booking.status === 'booked' || booking.status === 'attended',
      ).length;
      slotData.capacity += cls.max_capacity || 0;
      slotData.classes += 1;
      for (const booking of bookings) {
        if (booking.status !== 'attended') continue;
        const member = profiles.get(booking.user_id);
        const monthlyPrice = member?.plan
          ? planPrices.get(member.plan) || 0
          : 0;
        slotData.attributedRevenue +=
          monthlyPrice / Math.max(attendedVisits.get(booking.user_id) || 1, 1);
      }
      const coach = cls.coach_id ? profiles.get(cls.coach_id) : null;
      if (coach?.salary_tier_id) {
        slotData.coachCost +=
          coachRates.get(`${coach.salary_tier_id}:${cls.class_type}`) || 0;
      }
      slots.set(slot, slotData);

      const typeData = types.get(cls.class_type) || { noShows: 0, bookings: 0 };
      typeData.bookings += bookings.length;
      typeData.noShows += bookings.filter((booking) => booking.status === 'no_show').length;
      types.set(cls.class_type, typeData);
    }

    const lowOccupancy = Array.from(slots.entries())
      .map(([slot, value]) => ({
        slot,
        ...value,
        rate: value.capacity > 0 ? value.booked / value.capacity : 0,
        contribution: value.attributedRevenue - value.coachCost,
      }))
      .filter((value) => value.classes >= 2 && value.rate < 0.4)
      .sort((a, b) => a.rate - b.rate)
      .slice(0, 3)
      .map<CapacityInsight>((value) => ({
        id: `occupancy-${value.slot}`,
        kind: 'low_occupancy',
        title: `${value.slot} averages ${Math.round(value.rate * 100)}% occupancy`,
        detail: `Based on ${value.classes} completed classes (${value.booked}/${value.capacity} spots), estimated member-value contribution after coach pay is $${value.contribution.toFixed(0)}. Consider consolidating, moving, or promoting this slot.`,
        sampleSize: value.classes,
        params: {
          slot: value.slot,
          rate: Math.round(value.rate * 100),
          classes: value.classes,
          booked: value.booked,
          capacity: value.capacity,
          amount: Math.round(value.contribution),
        },
      }));

    const highDemand = Array.from(slots.entries())
      .map(([slot, value]) => ({
        slot,
        ...value,
        rate: value.capacity > 0 ? value.booked / value.capacity : 0,
        contribution: value.attributedRevenue - value.coachCost,
      }))
      .filter(
        (value) =>
          value.classes >= 2 && value.rate >= 0.85 && value.contribution > 0
      )
      .sort((a, b) => b.rate - a.rate)
      .slice(0, 2)
      .map<CapacityInsight>((value) => ({
        id: `demand-${value.slot}`,
        kind: 'high_demand',
        title: `${value.slot} is running at ${Math.round(value.rate * 100)}% occupancy`,
        detail: `Across ${value.classes} classes, estimated member-value contribution after coach pay is $${value.contribution.toFixed(0)}. Test added capacity or an adjacent time slot.`,
        sampleSize: value.classes,
        params: {
          slot: value.slot,
          rate: Math.round(value.rate * 100),
          classes: value.classes,
          amount: Math.round(value.contribution),
        },
      }));

    const noShows = Array.from(types.entries())
      .map(([classType, value]) => ({
        classType,
        ...value,
        rate: value.bookings > 0 ? value.noShows / value.bookings : 0,
      }))
      .filter((value) => value.bookings >= 5 && value.noShows > 0 && value.rate >= 0.15)
      .sort((a, b) => b.rate - a.rate)
      .slice(0, 2)
      .map<CapacityInsight>((value) => ({
        id: `no-show-${value.classType}`,
        kind: 'no_show',
        title: `${value.classType}: ${Math.round(value.rate * 100)}% no-show rate`,
        detail: `${value.noShows} no-shows across ${value.bookings} bookings in the last 30 days. Review reminders or cancellation policy.`,
        sampleSize: value.bookings,
        params: {
          type: value.classType,
          rate: Math.round(value.rate * 100),
          noShows: value.noShows,
          bookings: value.bookings,
        },
      }));

    return [...highDemand, ...lowOccupancy, ...noShows];
  },

  /**
   * Updates the status of a single booking via the Admin API
   * (Bypasses RLS using service role in API)
   */
  async updateBookingStatus(
    bookingId: string,
    status: BookingStatus,
    options?: { override?: boolean }
  ): Promise<void> {
    const response = await fetch('/api/admin/bookings', {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ bookingId, status, override: Boolean(options?.override) }),
    });

    if (!response.ok) {
      const errorData = await response.json();
      const err = new Error(errorData.error || 'Failed to update status') as Error & { code?: string };
      err.code = errorData.code;
      throw err;
    }
  },

  /**
   * Bulk updates statuses for multiple bookings
   */
  async bulkUpdateStatus(bookingIds: string[], status: BookingStatus): Promise<void> {
    // Current API route only handles single updates.
    // For Phase 1, we still do multiple calls, but we prepare the central logic.
    // Future Phase 3 can update the API route to handle an array of IDs.
    const promises = bookingIds.map(id => this.updateBookingStatus(id, status));
    await Promise.all(promises);
  },

  async createBooking(classId: string, userId: string): Promise<Booking> {
    const response = await fetch('/api/admin/bookings', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ classId, userId }),
    });

    const data = await response.json();
    if (!response.ok) {
      throw new Error(data.error || 'Failed to add athlete');
    }

    return data.booking as Booking;
  },

  /** Preview (commit=false) or book athletes into a class and its weekly repeats. */
  async bookSeries(input: {
    classId: string;
    userIds: string[];
    weekdays: number[];
    untilDate: string;
    commit: boolean;
  }): Promise<SeriesBookingResult> {
    const response = await fetch('/api/admin/bookings/series', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(input),
    });
    const data = await response.json();
    if (!response.ok) throw new Error(data.error || 'Failed to add athlete');
    return data;
  },

  /** Preview (commit=false) or remove a booking and the athlete's following ones in its series. */
  async removeSeries(input: {
    bookingId: string;
    weekdays: number[];
    commit: boolean;
  }): Promise<{ items: { bookingId: string; classId: string; startTime: string }[]; removed: number }> {
    const response = await fetch('/api/admin/bookings/series', {
      method: 'DELETE',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(input),
    });
    const data = await response.json();
    if (!response.ok) throw new Error(data.error || 'Failed to remove athlete');
    return data;
  },

  async deleteBooking(bookingId: string): Promise<void> {
    const response = await fetch('/api/admin/bookings', {
      method: 'DELETE',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ bookingId }),
    });

    if (!response.ok) {
      const data = await response.json();
      throw new Error(data.error || 'Failed to remove athlete');
    }
  },

  /**
   * Deletes a class (if needed by other views)
   */
  async deleteClass(id: string): Promise<void> {
    const { error } = await supabase.from('classes').delete().eq('id', id);
    if (error) throw error;
  }
};
