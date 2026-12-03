import { describe, expect, it } from 'vitest';
import {
  classifySeries,
  classifySeriesGroup,
  matchSeriesClasses,
  normalizeWeekdays,
  seriesPlanWarning,
  type SeriesClass,
} from '@/lib/booking-series';
import { gymDateTimeToUtc } from '@/lib/utils/date';

const TZ = 'America/Caracas';
const NOW = new Date('2026-12-01T12:00:00Z');

let seq = 0;
function cls(date: string, time: string, extra: Partial<SeriesClass> = {}): SeriesClass {
  seq += 1;
  return {
    id: extra.id ?? `c${seq}`,
    start_time: gymDateTimeToUtc(date, time, TZ).toISOString(),
    class_type: 'WOD',
    is_cancelled: false,
    max_capacity: 10,
    ...extra,
  };
}

describe('matchSeriesClasses', () => {
  // 2026-12-07 is a Monday.
  const anchor = cls('2026-12-07', '08:00', { id: 'anchor' });

  it('keeps same type, same local time, chosen weekdays, up to the end date', () => {
    const mon2 = cls('2026-12-14', '08:00', { id: 'mon2' });
    const wed = cls('2026-12-09', '08:00', { id: 'wed' });
    const tue = cls('2026-12-08', '08:00', { id: 'tue' });
    const otherTime = cls('2026-12-14', '09:00');
    const otherType = cls('2026-12-14', '08:00', { class_type: 'Open Box' });
    const cancelled = cls('2026-12-21', '08:00', { is_cancelled: true });
    const tooLate = cls('2027-01-04', '08:00');

    const result = matchSeriesClasses({
      anchor,
      candidates: [mon2, wed, tue, otherTime, otherType, cancelled, tooLate, anchor],
      weekdays: [1, 3],
      untilDate: '2026-12-31',
      tz: TZ,
      now: NOW,
    });

    expect(result.map((c) => c.id)).toEqual(['anchor', 'wed', 'mon2']);
  });

  it('always includes the anchor but skips other classes already started', () => {
    const pastAnchor = cls('2026-11-30', '08:00', { id: 'past-anchor' });
    const alsoPast = cls('2026-12-01', '07:00', { id: 'also-past' });
    const result = matchSeriesClasses({
      anchor: pastAnchor,
      candidates: [alsoPast],
      weekdays: [0, 1, 2, 3, 4, 5, 6],
      untilDate: '2026-12-10',
      tz: TZ,
      now: NOW,
    });
    expect(result.map((c) => c.id)).toEqual(['past-anchor']);
  });
});

describe('matchSeriesClasses with a cancelled anchor', () => {
  it('skips the cancelled anchor but keeps the following weeks', () => {
    const cancelledAnchor = cls('2026-12-07', '08:00', { id: 'cancelled-anchor', is_cancelled: true });
    const next = cls('2026-12-14', '08:00', { id: 'next' });
    const result = matchSeriesClasses({
      anchor: cancelledAnchor,
      candidates: [cancelledAnchor, next],
      weekdays: [1],
      untilDate: '2026-12-31',
      tz: TZ,
      now: NOW,
    });
    expect(result.map((c) => c.id)).toEqual(['next']);
  });
});

describe('classifySeries', () => {
  it('marks already booked before full', () => {
    const a = cls('2026-12-07', '08:00', { id: 'a', max_capacity: 2 });
    const b = cls('2026-12-14', '08:00', { id: 'b', max_capacity: 2 });
    const c = cls('2026-12-21', '08:00', { id: 'c', max_capacity: 2 });
    const items = classifySeries([a, b, c], new Map([['a', 2], ['b', 2]]), new Set(['a']));
    expect(items.map((i) => i.status)).toEqual(['already_booked', 'full', 'book']);
  });
});

describe('classifySeriesGroup', () => {
  it('gives the last spot to the first athlete only', () => {
    const a = cls('2026-12-07', '08:00', { id: 'a', max_capacity: 3 });
    const b = cls('2026-12-14', '08:00', { id: 'b', max_capacity: 3 });
    const result = classifySeriesGroup([a, b], new Map([['a', 2], ['b', 0]]), [
      { userId: 'u1', bookedClassIds: new Set() },
      { userId: 'u2', bookedClassIds: new Set() },
      { userId: 'u3', bookedClassIds: new Set(['b']) },
    ]);
    expect(result.get('u1')?.map((i) => i.status)).toEqual(['book', 'book']);
    expect(result.get('u2')?.map((i) => i.status)).toEqual(['full', 'book']);
    expect(result.get('u3')?.map((i) => i.status)).toEqual(['full', 'already_booked']);
  });
});

describe('seriesPlanWarning', () => {
  const usage = { plan_period_start: null, plan_usage_offset: null, plan_usage_offset_week_start: null };
  const at = (date: string) => gymDateTimeToUtc(date, '08:00', TZ).toISOString();

  it('counts weeks that go over a weekly limit', () => {
    const warning = seriesPlanWarning({
      plan: { limit_type: 'weekly', weekly_limit: 2, session_limit: null, validity_days: null },
      usage,
      // Week of Dec 7 already has 2; week of Dec 14 has 1.
      existingStarts: [at('2026-12-08'), at('2026-12-10'), at('2026-12-15')],
      newStarts: [at('2026-12-07'), at('2026-12-14'), at('2026-12-21')],
      tz: TZ,
    });
    expect(warning).toEqual({ kind: 'weekly', limit: 2, weeksOver: 1 });
  });

  it('applies the usage offset only to its own week', () => {
    const warning = seriesPlanWarning({
      plan: { limit_type: 'weekly', weekly_limit: 1, session_limit: null, validity_days: null },
      usage: { ...usage, plan_usage_offset: 1, plan_usage_offset_week_start: '2026-12-07' },
      existingStarts: [],
      newStarts: [at('2026-12-07'), at('2026-12-14')],
      tz: TZ,
    });
    expect(warning).toEqual({ kind: 'weekly', limit: 1, weeksOver: 1 });
  });

  it('counts sessions over a period pack, only inside the period', () => {
    const warning = seriesPlanWarning({
      plan: { limit_type: 'period', weekly_limit: null, session_limit: 3, validity_days: 30 },
      usage: { ...usage, plan_period_start: '2026-12-01T04:00:00Z' },
      existingStarts: [at('2026-12-02')],
      newStarts: [at('2026-12-07'), at('2026-12-14'), at('2026-12-21'), at('2027-01-04')],
      tz: TZ,
    });
    expect(warning).toEqual({ kind: 'period', limit: 3, over: 1 });
  });

  it('returns null for unlimited plans', () => {
    expect(
      seriesPlanWarning({
        plan: { limit_type: 'none', weekly_limit: null, session_limit: null, validity_days: null },
        usage,
        existingStarts: [],
        newStarts: [at('2026-12-07')],
        tz: TZ,
      }),
    ).toBeNull();
  });
});

describe('normalizeWeekdays', () => {
  it('drops invalid values and duplicates', () => {
    expect(normalizeWeekdays([3, 1, 1, 7, -1, 'x', 0])).toEqual([0, 1, 3]);
    expect(normalizeWeekdays('1')).toEqual([]);
  });
});
