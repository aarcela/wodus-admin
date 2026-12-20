// Payment approval and rejection through the code staff actually use (financialService.approvePayment /
// rejectPayment on a signed-in client), against the production schema (PGlite) with RLS on. It checks what
// happens to the athlete's plan period for monthly plans, session packs ("period") and partial payments,
// who may approve (admin / manager yes, coach / member / other gym no), stale clicks, and that the desk-payment
// route (/api/admin/payments/register, TypeScript path) ends in the same place as approve_payment (SQL path).
// Push delivery is stubbed. No network.
import { afterEach, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest';
import { loadProdDb, seedTwoGyms, asOwner, T1, T2, PLAN1, U, type ProdDb } from '../sql/helpers/prod-db';
import { serviceClient, userClient, settled } from './helpers/pg-supabase';
import { routeEnv, adminOfGym1, notLoggedIn, call } from './helpers/route-env';

const state = vi.hoisted(() => ({ client: null as unknown }));
vi.mock('@/lib/supabase', () => ({
  supabase: new Proxy({}, { get: (_t, p) => (state.client as Record<string, unknown>)[p as string] }),
}));
vi.mock('@/lib/supabase-admin', async () => {
  const { routeEnv } = await import('./helpers/route-env');
  return { supabaseAdmin: new Proxy({}, { get: (_t, p) => (routeEnv.admin as never)[p] }) };
});
vi.mock('@/lib/require-staff-api', async () => {
  const { routeEnv } = await import('./helpers/route-env');
  return { requireStaffApi: async () => routeEnv.staff };
});
vi.mock('@/lib/push', () => ({ sendPaymentApprovedPush: vi.fn(async () => {}) }));

import { financialService, PaymentAlreadyReviewedError } from '@/lib/services/financialService';
import { POST as registerDeskPayment } from '@/app/api/admin/payments/register/route';

const TZ = 'America/Caracas';
let db: ProdDb;
const fetchMock = vi.fn();

type Profile = { is_solvent: boolean; plan_period_start: string | null; plan_usage_offset: number | null; plan_usage_offset_week_start: string | null };
const profile = async (id: string) =>
  (await db.query<Profile>(`select is_solvent, plan_period_start::text, plan_usage_offset, plan_usage_offset_week_start::text from profiles where id = $1`, [id])).rows[0];
const payStatus = async (id: string) =>
  (await db.query<{ status: string; rejection_reason: string | null }>(`select status, rejection_reason from payments where id = $1`, [id])).rows[0];

/** A pending payment stamped with the member's open period, the way the athlete app records it. */
async function pending(member: string, amount: number, ref = amount, tenant = T1) {
  return (await db.query<{ id: string }>(
    `insert into payments (user_id, tenant_id, amount, currency, status, reference_currency_amount, plan_period_start)
     values ($1,$2,$3,'USD','pending',$4,(select plan_period_start from profiles where id = $1)) returning id`,
    [member, tenant, amount, ref])).rows[0].id;
}
const as = (uid: string | null) => { state.client = userClient(db, uid); };

/** Gym-local date (YYYY-MM-DD) of a timestamp, via Postgres so the test does not reuse the code under test. */
const gymDay = async (iso: string) => (await db.query<{ d: string }>(`select (($1::timestamptz) at time zone $2)::date::text d`, [iso, TZ])).rows[0].d;
const today = async () => (await db.query<{ d: string }>(`select (now() at time zone $1)::date::text d`, [TZ])).rows[0].d;

async function makePlan(over: { limit_type: string; price?: number; session_limit?: number | null; validity_days?: number | null; weekly_limit?: number | null }) {
  await db.query(
    `update membership_plans set limit_type = $2::plan_limit_type, price_usd = $3, session_limit = $4, validity_days = $5, weekly_limit = $6 where id = $1`,
    [PLAN1, over.limit_type, over.price ?? 50, over.session_limit ?? null, over.validity_days ?? null, over.weekly_limit ?? null]);
}
/** Member 1 owes: renew date 2 days ago on the 15th-ish billing day, not solvent, with leftover usage offset. */
async function overdueMember(id: string = U.m1, daysAgo = 2) {
  await db.query(
    `update profiles set plan_period_start = (((now() at time zone 'America/Caracas')::date - $2::int)::timestamp at time zone 'America/Caracas'),
            is_solvent = false, plan_usage_offset = 3, plan_usage_offset_week_start = '2026-01-05' where id = $1`, [id, daysAgo]);
}

beforeAll(async () => { db = await loadProdDb(); }, 120000);
beforeEach(async () => {
  await seedTwoGyms(db);
  routeEnv.admin = serviceClient(db);
  routeEnv.staff = adminOfGym1();
  fetchMock.mockReset().mockResolvedValue({ ok: true });
  vi.stubGlobal('fetch', fetchMock);
  vi.spyOn(console, 'error').mockImplementation(() => {});
  as(U.admin1);
});
afterEach(async () => { await settled(db); vi.unstubAllGlobals(); vi.restoreAllMocks(); await asOwner(db); });

describe('approving a payment: monthly plan', () => {
  it('a full payment makes the athlete solvent, resets usage and moves the renew date to the next billing day (same day of month, in the future)', async () => {
    await overdueMember();
    const before = await profile(U.m1);
    const id = await pending(U.m1, 50);
    expect(await financialService.approvePayment(id, U.m1)).toEqual({ activated: true });

    expect((await payStatus(id)).status).toBe('approved');
    const after = await profile(U.m1);
    expect(after).toMatchObject({ is_solvent: true, plan_usage_offset: 0, plan_usage_offset_week_start: null });
    const oldDay = await gymDay(before.plan_period_start!);
    const newDay = await gymDay(after.plan_period_start!);
    expect(oldDay.slice(8)).toBe(newDay.slice(8)); // billing day kept (the test picks a day <= 28 below if it matters)
    expect(newDay > (await today())).toBe(true);
    // exactly one month after the missed date, not skipping a month
    const oneMonth = (await db.query<{ d: string }>(`select (($1::date) + interval '1 month')::date::text d`, [oldDay])).rows[0].d;
    expect(newDay).toBe(oneMonth);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(JSON.parse(fetchMock.mock.calls[0][1].body)).toMatchObject({ userId: U.m1, status: 'approved' });
  });

  it('an athlete paying several months late is moved to the next future billing day, not just one month on', async () => {
    await overdueMember(U.m1, 75);
    const before = await profile(U.m1);
    await financialService.approvePayment(await pending(U.m1, 50), U.m1);
    const after = await profile(U.m1);
    const newDay = await gymDay(after.plan_period_start!);
    expect(newDay > (await today())).toBe(true);
    // one month earlier would be in the past or today: the date moved the minimum number of months
    const prev = (await db.query<{ d: string }>(`select (($1::date) - interval '1 month')::date::text d`, [newDay])).rows[0].d;
    expect(prev <= (await today())).toBe(true);
    expect(await gymDay(before.plan_period_start!)).not.toBe(newDay);
  });

  it('a payment worth more than the price also activates', async () => {
    await overdueMember();
    expect((await financialService.approvePayment(await pending(U.m1, 80), U.m1)).activated).toBe(true);
    expect((await profile(U.m1)).is_solvent).toBe(true);
  });

  it('a free plan (price 0) activates on approval', async () => {
    await makePlan({ limit_type: 'none', price: 0 });
    await overdueMember();
    expect((await financialService.approvePayment(await pending(U.m1, 0), U.m1)).activated).toBe(true);
  });

  it('an athlete with no plan is activated and given a renew date', async () => {
    await db.query(`update profiles set plan = null, is_solvent = false, plan_period_start = null where id = $1`, [U.m1]);
    const id = await pending(U.m1, 50);
    expect((await financialService.approvePayment(id, U.m1)).activated).toBe(true);
    const after = await profile(U.m1);
    expect(after.is_solvent).toBe(true);
    expect(after.plan_period_start).not.toBeNull();
  });
});

describe('approving a payment: session packs (limit_type "period")', () => {
  it('a full payment restarts the pack today: period start = now, usage offset 0, solvent', async () => {
    await makePlan({ limit_type: 'period', price: 40, session_limit: 10, validity_days: 30 });
    await overdueMember(U.m1, 40);
    const t0 = Date.now();
    expect((await financialService.approvePayment(await pending(U.m1, 40), U.m1)).activated).toBe(true);
    const after = await profile(U.m1);
    expect(after).toMatchObject({ is_solvent: true, plan_usage_offset: 0, plan_usage_offset_week_start: null });
    expect(Math.abs(new Date(after.plan_period_start!).getTime() - t0)).toBeLessThan(60_000);
  });

  it('after approving, the athlete is no longer overdue and can book again', async () => {
    await makePlan({ limit_type: 'period', price: 40, session_limit: 10, validity_days: 30 });
    await overdueMember(U.m1, 40);
    const c = (await db.query<{ id: string }>(`insert into classes (start_time, end_time, max_capacity, tenant_id) values (now() + interval '30 hours', now() + interval '31 hours', 5, $1) returning id`, [T1])).rows[0].id;
    const book = async () => userClient(db, U.m1).rpc('book_class', { class_row_id: c });
    expect(((await book()) as { data: { status: string } }).data.status).toBe('error');
    await financialService.approvePayment(await pending(U.m1, 40), U.m1);
    expect(((await book()) as { data: { status: string } }).data.status).toBe('success');
  });
});

describe('approving a payment: partial payments (abonos)', () => {
  it('a partial payment is approved but the athlete stays unpaid and the period does not move', async () => {
    await overdueMember();
    const before = await profile(U.m1);
    const id = await pending(U.m1, 20);
    expect(await financialService.approvePayment(id, U.m1)).toEqual({ activated: false });
    expect((await payStatus(id)).status).toBe('approved');
    expect(await profile(U.m1)).toEqual(before);
  });

  it('the remaining part completes the period: only the second approval activates', async () => {
    await overdueMember();
    const before = await profile(U.m1);
    expect((await financialService.approvePayment(await pending(U.m1, 20), U.m1)).activated).toBe(false);
    expect((await financialService.approvePayment(await pending(U.m1, 29.99), U.m1)).activated).toBe(false);
    expect((await profile(U.m1)).is_solvent).toBe(false);
    expect((await financialService.approvePayment(await pending(U.m1, 0.01), U.m1)).activated).toBe(true);
    const after = await profile(U.m1);
    expect(after.is_solvent).toBe(true);
    expect(after.plan_period_start).not.toBe(before.plan_period_start);
  });

  it('counts the reference-currency amount, so a payment in bolívares adds up toward the USD price', async () => {
    await overdueMember();
    // 3 000 Bs received, worth 30 USD at the rate of that day: 30 + 20 = 50
    const bs = (await db.query<{ id: string }>(
      `insert into payments (user_id, tenant_id, amount, currency, status, reference_currency_amount, plan_period_start)
       values ($1,$2,3000,'VES','pending',30,(select plan_period_start from profiles where id=$1)) returning id`, [U.m1, T1])).rows[0].id;
    expect((await financialService.approvePayment(bs, U.m1)).activated).toBe(false);
    expect((await financialService.approvePayment(await pending(U.m1, 20), U.m1)).activated).toBe(true);
  });

  it('payments of an earlier, already closed period do not count toward the new one', async () => {
    await overdueMember();
    await db.query(`insert into payments (user_id, tenant_id, amount, status, reference_currency_amount, plan_period_start) values ($1,$2,50,'approved',50, now() - interval '90 days')`, [U.m1, T1]);
    expect((await financialService.approvePayment(await pending(U.m1, 20), U.m1)).activated).toBe(false);
  });

  it('a rejected payment never counts toward the balance', async () => {
    await overdueMember();
    const bad = await pending(U.m1, 30);
    await financialService.rejectPayment(bad, U.m1, 'wrong reference');
    expect((await financialService.approvePayment(await pending(U.m1, 30), U.m1)).activated).toBe(false);
  });
});

describe('who may approve', () => {
  it('a manager can approve', async () => {
    await overdueMember();
    as(U.manager1);
    expect((await financialService.approvePayment(await pending(U.m1, 50), U.m1)).activated).toBe(true);
  });

  it('a coach cannot: the call fails, the payment stays pending and the athlete is unchanged', async () => {
    await overdueMember();
    const before = await profile(U.m1);
    const id = await pending(U.m1, 50);
    as(U.coach1);
    await expect(financialService.approvePayment(id, U.m1)).rejects.toMatchObject({ message: expect.stringMatching(/not authorized/i) });
    expect((await payStatus(id)).status).toBe('pending');
    expect(await profile(U.m1)).toEqual(before);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('a member cannot approve their own payment', async () => {
    await overdueMember();
    const id = await pending(U.m1, 50);
    as(U.m1);
    await expect(financialService.approvePayment(id, U.m1)).rejects.toMatchObject({ message: expect.stringMatching(/not authorized/i) });
    expect((await payStatus(id)).status).toBe('pending');
  });

  it('an admin of another gym cannot (payment "not found" for them) and a logged-out client cannot', async () => {
    const id = await pending(U.m1, 50);
    as(U.admin2);
    await expect(financialService.approvePayment(id, U.m1)).rejects.toMatchObject({ message: expect.stringMatching(/payment not found/i) });
    as(null);
    await expect(financialService.approvePayment(id, U.m1)).rejects.toBeTruthy();
    expect((await payStatus(id)).status).toBe('pending');
  });

  it('a payment whose athlete is in another gym than the payment is refused', async () => {
    const id = await pending(U.member2, 50, 50, T1); // payment says gym 1, the athlete belongs to gym 2
    await expect(financialService.approvePayment(id, U.member2)).rejects.toMatchObject({ message: expect.stringMatching(/athlete not found/i) });
    expect((await payStatus(id)).status).toBe('pending');
  });
});

describe('stale clicks and double clicks', () => {
  it('approving the same payment twice advances the period once and reports "already reviewed"', async () => {
    await overdueMember();
    const id = await pending(U.m1, 50);
    await financialService.approvePayment(id, U.m1);
    const once = await profile(U.m1);
    await expect(financialService.approvePayment(id, U.m1)).rejects.toBeInstanceOf(PaymentAlreadyReviewedError);
    expect(await profile(U.m1)).toEqual(once);
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it('a rejected payment cannot be approved afterwards', async () => {
    await overdueMember();
    const before = await profile(U.m1);
    const id = await pending(U.m1, 50);
    await financialService.rejectPayment(id, U.m1, 'blurry proof');
    await expect(financialService.approvePayment(id, U.m1)).rejects.toBeInstanceOf(PaymentAlreadyReviewedError);
    expect((await payStatus(id)).status).toBe('rejected');
    expect(await profile(U.m1)).toEqual(before);
  });
});

describe('rejecting a payment', () => {
  it('stores the reason, notifies the athlete and leaves the plan period alone', async () => {
    await overdueMember();
    const before = await profile(U.m1);
    const id = await pending(U.m1, 50);
    await financialService.rejectPayment(id, U.m1, 'reference does not match');
    expect(await payStatus(id)).toEqual({ status: 'rejected', rejection_reason: 'reference does not match' });
    expect(await profile(U.m1)).toEqual(before);
    expect(JSON.parse(fetchMock.mock.calls[0][1].body)).toMatchObject({ userId: U.m1, status: 'rejected', reason: 'reference does not match' });
  });

  it('cannot reject twice, nor reject an approved payment (stale click)', async () => {
    await overdueMember();
    const a = await pending(U.m1, 50);
    await financialService.rejectPayment(a, U.m1);
    await expect(financialService.rejectPayment(a, U.m1)).rejects.toBeInstanceOf(PaymentAlreadyReviewedError);
    const b = await pending(U.m1, 50);
    await financialService.approvePayment(b, U.m1);
    await expect(financialService.rejectPayment(b, U.m1)).rejects.toBeInstanceOf(PaymentAlreadyReviewedError);
    expect((await payStatus(b)).status).toBe('approved');
  });

  it('an admin of another gym cannot reject this gym\'s payment (RLS hides it)', async () => {
    const id = await pending(U.m1, 50);
    as(U.admin2);
    await expect(financialService.rejectPayment(id, U.m1)).rejects.toBeInstanceOf(PaymentAlreadyReviewedError);
    expect((await payStatus(id)).status).toBe('pending');
  });

  it('a member cannot reject (or edit) payments, even their own', async () => {
    const id = await pending(U.m1, 50);
    as(U.m1);
    await expect(financialService.rejectPayment(id, U.m1)).rejects.toBeInstanceOf(PaymentAlreadyReviewedError);
    expect((await payStatus(id)).status).toBe('pending');
  });

  // BUG / KNOWN ISSUE (security audit #5, PR #31 block B): the database lets a coach UPDATE payments, so a coach can
  // reject (and by plain UPDATE approve) through the client. The dashboard is admin/manager only; the database is not.
  // Kept as it.fails: it asserts the safe behaviour and starts passing (flip to `it`) once block B is applied.
  it.fails('a coach cannot reject a payment', async () => {
    const id = await pending(U.m1, 50);
    as(U.coach1);
    await expect(financialService.rejectPayment(id, U.m1)).rejects.toBeTruthy();
    expect((await payStatus(id)).status).toBe('pending');
  });
});

describe('desk payments (POST /api/admin/payments/register) and approve_payment agree', () => {
  const desk = (userId: string, amount: number, extra: Record<string, unknown> = {}) =>
    call(registerDeskPayment, { userId, amount, currency: 'USD', referenceAmount: amount, method: 'Cash', ...extra });

  it('a full desk payment is stored approved and renews the athlete', async () => {
    await overdueMember();
    const res = await desk(U.m1, 50);
    expect(res).toMatchObject({ status: 200, json: { activated: true, duplicate: false } });
    expect((await payStatus(res.json.id)).status).toBe('approved');
    expect((await profile(U.m1)).is_solvent).toBe(true);
  });

  it('a partial desk payment leaves the athlete unpaid; the rest completes it', async () => {
    await overdueMember();
    const first = await desk(U.m1, 20, { method: 'Cash' });
    expect(first.json.activated).toBe(false);
    expect((await profile(U.m1)).is_solvent).toBe(false);
    const second = await desk(U.m1, 30, { method: 'Zelle' });
    expect(second.json.activated).toBe(true);
    expect((await profile(U.m1)).is_solvent).toBe(true);
  });

  it('a double click within 30 seconds records the money once and renews once', async () => {
    await overdueMember();
    const a = await desk(U.m1, 50);
    const afterFirst = await profile(U.m1);
    const b = await desk(U.m1, 50);
    expect(b.json).toMatchObject({ id: a.json.id, duplicate: true, activated: false });
    expect(await profile(U.m1)).toEqual(afterFirst);
    expect((await db.query(`select count(*)::int n from payments where user_id = $1`, [U.m1])).rows[0]).toEqual({ n: 1 });
  });

  it.each([
    ['monthly plan', { limit_type: 'none' }],
    ['session pack', { limit_type: 'period', session_limit: 10, validity_days: 30 }],
    ['weekly plan', { limit_type: 'weekly', weekly_limit: 3 }],
  ])('%s: the SQL approve_payment and the TypeScript desk path give the same period and solvency', async (_name, plan) => {
    await makePlan({ ...plan, price: 50 });
    await overdueMember(U.m1, 5);
    await overdueMember(U.m2, 5);
    await financialService.approvePayment(await pending(U.m1, 50), U.m1);
    expect((await desk(U.m2, 50)).json.activated).toBe(true);
    const [viaRpc, viaDesk] = [await profile(U.m1), await profile(U.m2)];
    expect(viaDesk.is_solvent).toBe(viaRpc.is_solvent);
    expect(viaDesk.plan_usage_offset).toBe(viaRpc.plan_usage_offset);
    expect(viaDesk.plan_usage_offset_week_start).toBe(viaRpc.plan_usage_offset_week_start);
    // 'period' plans start now (a few ms apart); the others land on the exact same billing day
    const gap = Math.abs(new Date(viaDesk.plan_period_start!).getTime() - new Date(viaRpc.plan_period_start!).getTime());
    expect(gap).toBeLessThan(plan.limit_type === 'period' ? 60_000 : 1);
  });

  it('an athlete of another gym is "not found" (404) and a payment method of another gym is refused (404)', async () => {
    expect((await desk(U.member2, 50)).status).toBe(404);
    const pm = (await db.query<{ id: string }>(`insert into payment_methods (tenant_id, label, details) values ($1,'Other gym cash','n/a') returning id`, [T2])).rows[0];
    expect((await desk(U.m1, 50, { paymentMethodId: pm.id })).status).toBe(404);
    expect((await db.query(`select count(*)::int n from payments`)).rows[0]).toEqual({ n: 0 });
  });

  it('validates the input (400) and needs a login (401)', async () => {
    expect((await call(registerDeskPayment, { userId: U.m1 })).status).toBe(400);
    expect((await desk(U.m1, -5)).status).toBe(400);
    expect((await desk(U.m1, 50, { referenceAmount: -1 })).status).toBe(400);
    routeEnv.staff = notLoggedIn();
    expect((await desk(U.m1, 50)).status).toBe(401);
  });
});
