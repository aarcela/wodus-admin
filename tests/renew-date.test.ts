import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { getRenewDateInputValue, nextMonthlyRenewDate, renewDateToIso } from '@/lib/renew-date';

const TZ = 'America/Caracas';

describe('nextMonthlyRenewDate', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date('2026-11-28T15:00:00Z'));
  });
  afterEach(() => vi.useRealTimers());

  it('is one month from today when there is no current date', () => {
    expect(nextMonthlyRenewDate(null, TZ)).toBe('2026-12-28');
  });

  it('keeps a future renew date as is', () => {
    expect(nextMonthlyRenewDate('2026-12-05T04:00:00.000Z', TZ)).toBe('2026-12-05');
  });

  it('rolls a past date forward, keeping the billing day', () => {
    expect(nextMonthlyRenewDate('2026-08-10T04:00:00.000Z', TZ)).toBe('2026-12-10');
  });

  it('treats today as past, so the next renewal is a month away', () => {
    expect(nextMonthlyRenewDate('2026-11-28T04:00:00.000Z', TZ)).toBe('2026-12-28');
  });

  it('clamps day 31 to the end of shorter months', () => {
    vi.setSystemTime(new Date('2027-02-01T15:00:00Z'));
    expect(nextMonthlyRenewDate('2027-01-31T04:00:00.000Z', TZ)).toBe('2027-02-28');
  });
});

describe('renewDateToIso', () => {
  it('stores midnight in the gym timezone', () => {
    expect(renewDateToIso('2026-12-10', TZ)).toBe('2026-12-10T04:00:00.000Z');
  });
});

describe('getRenewDateInputValue', () => {
  it('prefers the stored period start', () => {
    expect(getRenewDateInputValue({ plan_period_start: '2026-12-10T04:00:00.000Z' }, TZ)).toBe('2026-12-10');
  });

  it('is a month after the last payment when solvent', () => {
    expect(
      getRenewDateInputValue({ last_payment_date: '2026-12-15T15:00:00Z', is_solvent: true }, TZ),
    ).toBe('2027-01-15');
  });

  it('is the last payment day when not solvent', () => {
    expect(
      getRenewDateInputValue({ last_payment_date: '2026-11-15T15:00:00Z', is_solvent: false }, TZ),
    ).toBe('2026-11-15');
  });
});
