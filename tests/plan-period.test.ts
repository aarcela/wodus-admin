import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  buildPaymentApprovedProfileUpdate,
  getMemberPeriodBalance,
  getPlanLimitType,
} from '@/lib/plan-period';
import { fakeSupabase } from './fake-supabase';

const TENANT = 't1';
const USER = 'u1';
const PERIOD = '2026-11-10T04:00:00.000Z';

function db(opts: {
  limitType?: string | null;
  weeklyLimit?: number | null;
  price?: number;
  payments?: { amount: number; status?: string; period?: string | null; user?: string }[];
  plan?: string | null;
  periodStart?: string | null;
}) {
  return fakeSupabase({
    profiles: [
      {
        id: USER,
        plan: opts.plan === undefined ? 'p1' : opts.plan,
        tenant_id: TENANT,
        plan_period_start: opts.periodStart === undefined ? PERIOD : opts.periodStart,
      },
    ],
    membership_plans: [
      {
        id: 'p1',
        tenant_id: TENANT,
        price_usd: opts.price ?? 50,
        limit_type: opts.limitType ?? null,
        weekly_limit: opts.weeklyLimit ?? null,
      },
    ],
    payments: (opts.payments ?? []).map((p) => ({
      user_id: p.user ?? USER,
      status: p.status ?? 'approved',
      plan_period_start: p.period === undefined ? PERIOD : p.period,
      reference_currency_amount: p.amount,
    })),
    tenants: [{ id: TENANT, settings: { timezone: 'America/Caracas' } }],
  });
}

describe('getPlanLimitType', () => {
  it('uses limit_type when set', async () => {
    expect(await getPlanLimitType(db({ limitType: 'period' }), 'p1', TENANT)).toBe('period');
  });

  it('falls back to weekly when only weekly_limit is set', async () => {
    expect(await getPlanLimitType(db({ weeklyLimit: 3 }), 'p1', TENANT)).toBe('weekly');
  });

  it('defaults to none', async () => {
    expect(await getPlanLimitType(db({}), 'p1', TENANT)).toBe('none');
  });

  it('ignores plans from another gym', async () => {
    expect(await getPlanLimitType(db({ limitType: 'period' }), 'p1', 'other')).toBe('none');
  });
});

describe('getMemberPeriodBalance', () => {
  it('sums only approved payments for the open period', async () => {
    const client = db({
      payments: [
        { amount: 20 },
        { amount: 15 },
        { amount: 100, status: 'pending' },
        { amount: 100, status: 'rejected' },
        { amount: 100, period: '2026-10-10T04:00:00.000Z' },
        { amount: 100, user: 'someone-else' },
      ],
    });
    expect(await getMemberPeriodBalance(client, USER, 50, PERIOD)).toEqual({
      due: 50,
      paid: 35,
      remaining: 15,
    });
  });

  it('never reports a negative remaining balance', async () => {
    const client = db({ payments: [{ amount: 80 }] });
    expect((await getMemberPeriodBalance(client, USER, 50, PERIOD)).remaining).toBe(0);
  });

  it('matches payments with no period when the member has none', async () => {
    const client = db({ payments: [{ amount: 30, period: null }, { amount: 30 }] });
    expect((await getMemberPeriodBalance(client, USER, 50, null)).paid).toBe(30);
  });
});

describe('buildPaymentApprovedProfileUpdate', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date('2026-11-28T15:00:00Z'));
  });
  afterEach(() => vi.useRealTimers());

  it('returns null while the period is only partly paid', async () => {
    const client = db({ price: 50, payments: [{ amount: 30 }] });
    expect(await buildPaymentApprovedProfileUpdate(client, USER, TENANT)).toBeNull();
  });

  it('activates and moves the renew date forward one month once fully paid', async () => {
    const client = db({ price: 50, payments: [{ amount: 30 }, { amount: 20 }] });
    const update = await buildPaymentApprovedProfileUpdate(client, USER, TENANT);
    expect(update).toMatchObject({ is_solvent: true, plan_usage_offset: 0 });
    // Billing day 10 (Caracas) is kept; next one after Nov 28 is Dec 10.
    expect(update?.plan_period_start).toBe('2026-12-10T04:00:00.000Z');
  });

  it('starts a period plan from now', async () => {
    const client = db({ price: 50, limitType: 'period', payments: [{ amount: 50 }] });
    const update = await buildPaymentApprovedProfileUpdate(client, USER, TENANT);
    expect(update?.plan_period_start).toBe('2026-11-28T15:00:00.000Z');
  });

  it('activates a member with no plan without checking a balance', async () => {
    const client = db({ plan: null, periodStart: null });
    const update = await buildPaymentApprovedProfileUpdate(client, USER, TENANT);
    expect(update).toMatchObject({ is_solvent: true });
    expect(update?.plan_period_start).toBe('2026-12-28T04:00:00.000Z');
  });

  it('treats a free plan as already paid', async () => {
    const client = db({ price: 0 });
    expect(await buildPaymentApprovedProfileUpdate(client, USER, TENANT)).toMatchObject({ is_solvent: true });
  });
});
