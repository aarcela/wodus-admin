/**
 * "Book every week" from Check-in. Classes created with Repeat are separate rows, so a series
 * is found by matching: same class type, same gym-local start time, chosen weekdays, up to an
 * end date. Plan limits only produce a warning here; staff can still confirm.
 */
import { addDaysToDateStr, getGymDateFromIso, getGymTimeLabel, getGymWeekRange, weekdayIndex } from '@/lib/utils/date';
import type { PlanLimitType } from '@/lib/types/gym';

/** Longest range staff can book or clear in one go. */
export const MAX_SERIES_DAYS = 182;
/** Most athletes staff can book into a series at once. */
export const MAX_SERIES_ATHLETES = 10;

export type SeriesClass = {
  id: string;
  start_time: string;
  class_type: string;
  is_cancelled: boolean;
  max_capacity: number;
};

export type SeriesItemStatus = 'book' | 'full' | 'already_booked';

export type SeriesItem = {
  classId: string;
  startTime: string;
  status: SeriesItemStatus;
};

export type SeriesPlan = {
  limit_type: PlanLimitType | null;
  weekly_limit: number | null;
  session_limit: number | null;
  validity_days: number | null;
};

export type SeriesUsage = {
  plan_period_start: string | null;
  plan_usage_offset: number | null;
  plan_usage_offset_week_start: string | null;
};

export type SeriesPlanWarning =
  | { kind: 'weekly'; limit: number; weeksOver: number }
  | { kind: 'period'; limit: number; over: number };

export type SeriesAthleteResult = {
  userId: string;
  /** Membership overdue: the app would block this athlete's own bookings. Staff can still book. */
  overdue: boolean;
  items: SeriesItem[];
  planWarning: SeriesPlanWarning | null;
  /** Last gym-local day of the athlete's plan period, when the plan has one. */
  planPeriodEnd: string | null;
  booked: number;
};

export type SeriesBookingResult = {
  athletes: SeriesAthleteResult[];
  booked: number;
};

export function isValidDateStr(value: unknown): value is string {
  return typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value);
}

export function normalizeWeekdays(value: unknown): number[] {
  if (!Array.isArray(value)) return [];
  const days = value.filter((d): d is number => Number.isInteger(d) && d >= 0 && d <= 6);
  return [...new Set(days)].sort((a, b) => a - b);
}

/** Last day staff may pick as "until" for a series starting on `anchorDate`. */
export function maxSeriesUntil(anchorDate: string): string {
  return addDaysToDateStr(anchorDate, MAX_SERIES_DAYS);
}

/**
 * Classes in the series of `anchor`, oldest first. The anchor is included even if it already
 * started (staff add walk-ins to the running class), but never when cancelled. Later classes
 * must start in the future and not be cancelled.
 */
export function matchSeriesClasses<T extends SeriesClass>(opts: {
  anchor: T;
  candidates: T[];
  weekdays: number[];
  untilDate: string;
  tz: string;
  now?: Date;
}): T[] {
  const { anchor, candidates, weekdays, untilDate, tz } = opts;
  const nowMs = (opts.now ?? new Date()).getTime();
  const anchorStart = new Date(anchor.start_time).getTime();
  const anchorDate = getGymDateFromIso(anchor.start_time, tz);
  const anchorTime = getGymTimeLabel(anchor.start_time, tz);
  const days = new Set(weekdays);

  const matches = candidates.filter((cls) => {
    if (cls.id === anchor.id) return !cls.is_cancelled;
    if (cls.is_cancelled || cls.class_type !== anchor.class_type) return false;
    const start = new Date(cls.start_time).getTime();
    if (start <= anchorStart || start <= nowMs) return false;
    const day = getGymDateFromIso(cls.start_time, tz);
    if (day < anchorDate || day > untilDate) return false;
    if (!days.has(weekdayIndex(day))) return false;
    return getGymTimeLabel(cls.start_time, tz) === anchorTime;
  });

  if (!anchor.is_cancelled && !matches.some((cls) => cls.id === anchor.id)) matches.push(anchor);
  return matches.sort((a, b) => new Date(a.start_time).getTime() - new Date(b.start_time).getTime());
}

/** Splits matched classes into book / full / already booked. */
export function classifySeries(
  classes: SeriesClass[],
  occupancy: Map<string, number>,
  bookedClassIds: Set<string>,
): SeriesItem[] {
  return classes.map((cls) => {
    let status: SeriesItemStatus = 'book';
    if (bookedClassIds.has(cls.id)) status = 'already_booked';
    else if ((occupancy.get(cls.id) ?? 0) >= cls.max_capacity) status = 'full';
    return { classId: cls.id, startTime: cls.start_time, status };
  });
}

/**
 * Classifies several athletes against the same classes, in order. Each spot given to one
 * athlete counts for the next, so two athletes never get the last spot of a class.
 */
export function classifySeriesGroup(
  classes: SeriesClass[],
  occupancy: Map<string, number>,
  bookedByAthlete: { userId: string; bookedClassIds: Set<string> }[],
): Map<string, SeriesItem[]> {
  const running = new Map(occupancy);
  const result = new Map<string, SeriesItem[]>();
  for (const { userId, bookedClassIds } of bookedByAthlete) {
    const items = classifySeries(classes, running, bookedClassIds);
    for (const item of items) {
      if (item.status === 'book') running.set(item.classId, (running.get(item.classId) ?? 0) + 1);
    }
    result.set(userId, items);
  }
  return result;
}

function effectiveLimitType(plan: SeriesPlan): PlanLimitType {
  if (plan.limit_type) return plan.limit_type;
  return plan.weekly_limit && plan.weekly_limit > 0 ? 'weekly' : 'none';
}

/**
 * Same counting rules as `private.capacity_booking_error` (no_show does not count), applied to
 * the athlete's current bookings plus the new ones. Weeks are Monday-first in the gym's zone.
 */
export function seriesPlanWarning(opts: {
  plan: SeriesPlan | null;
  usage: SeriesUsage;
  existingStarts: string[];
  newStarts: string[];
  tz: string;
  now?: Date;
}): SeriesPlanWarning | null {
  const { plan, usage, existingStarts, newStarts, tz } = opts;
  if (!plan || newStarts.length === 0) return null;
  const type = effectiveLimitType(plan);

  if (type === 'weekly' && plan.weekly_limit && plan.weekly_limit > 0) {
    const weekOf = (iso: string) => getGymWeekRange(getGymDateFromIso(iso, tz), tz).startDate;
    const counts = new Map<string, number>();
    for (const iso of [...existingStarts, ...newStarts]) {
      const week = weekOf(iso);
      counts.set(week, (counts.get(week) ?? 0) + 1);
    }
    const newWeeks = new Set(newStarts.map(weekOf));
    let weeksOver = 0;
    for (const week of newWeeks) {
      const offset = usage.plan_usage_offset_week_start?.slice(0, 10) === week ? usage.plan_usage_offset ?? 0 : 0;
      if ((counts.get(week) ?? 0) + offset > plan.weekly_limit) weeksOver += 1;
    }
    return weeksOver > 0 ? { kind: 'weekly', limit: plan.weekly_limit, weeksOver } : null;
  }

  if (
    type === 'period' &&
    plan.session_limit && plan.session_limit > 0 &&
    plan.validity_days && plan.validity_days > 0
  ) {
    const start = new Date(usage.plan_period_start ?? (opts.now ?? new Date()).toISOString()).getTime();
    const end = start + plan.validity_days * 86_400_000;
    const inPeriod = (iso: string) => {
      const ms = new Date(iso).getTime();
      return ms >= start && ms < end;
    };
    const existing = existingStarts.filter(inPeriod).length + (usage.plan_usage_offset ?? 0);
    const added = newStarts.filter(inPeriod).length;
    const over = Math.min(added, existing + added - plan.session_limit);
    return over > 0 ? { kind: 'period', limit: plan.session_limit, over } : null;
  }

  return null;
}
