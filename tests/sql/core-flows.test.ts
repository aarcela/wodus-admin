// Core member flows (book, waitlist, cancel) run against the real production schema snapshot
// (supabase/snapshots/prod-2026-11-30/schema.sql) in an in-process Postgres (PGlite).
// The functions under test are production's own: public.book_class, cancel_booking,
// join_class_waitlist, leave_class_waitlist and the waitlist autopilot triggers.
// Limits: single connection, so no real concurrency (the FOR UPDATE row locks are not exercised);
// pg_cron / pg_net / storage are not loaded. See tests/sql/README.md.
import { beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { readFileSync } from 'node:fs';
import {
  type ProdDb, loadProdDb, seedTwoGyms, createClass, as, T1, U,
} from './helpers/prod-db';

type Row = Record<string, unknown>;
let db: ProdDb;

const rpc = async (uid: string, fn: string, classId: string) =>
  as(db, uid, async () => (await db.query<{ r: Row }>(`select public.${fn}($1) as r`, [classId])).rows[0].r);
const book = (uid: string, classId: string) => rpc(uid, 'book_class', classId);
const cancel = (uid: string, classId: string) => rpc(uid, 'cancel_booking', classId);
const join = (uid: string, classId: string) => rpc(uid, 'join_class_waitlist', classId);
const leave = (uid: string, classId: string) => rpc(uid, 'leave_class_waitlist', classId);

const bookingUsers = async (classId: string) =>
  (await db.query<{ user_id: string }>(`select user_id from bookings where class_id=$1 and status in ('booked','attended') order by created_at, user_id`, [classId])).rows.map((r) => r.user_id);
const waitlist = async (classId: string, user: string) =>
  (await db.query<{ status: string; status_reason: string | null }>(`select status, status_reason from class_waitlist where class_id=$1 and user_id=$2 order by joined_at desc`, [classId, user])).rows[0];

describe('production snapshot loads into PGlite', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);

  it('applies every non-storage, non-extension statement of the snapshot', () => {
    expect(db.report.failed).toEqual([]);
    expect(db.report.applied).toBeGreaterThan(700);
  });

  it('has the 42 public tables, all with RLS enabled, and the core functions', async () => {
    const t = await db.query<{ n: number; rls: number }>(`select count(*)::int n, count(*) filter (where relrowsecurity)::int rls from pg_class c join pg_namespace s on s.oid=c.relnamespace where s.nspname='public' and c.relkind='r'`);
    expect(t.rows[0]).toEqual({ n: 42, rls: 42 });
    const f = await db.query<{ proname: string }>(`select proname from pg_proc p join pg_namespace s on s.oid=p.pronamespace where s.nspname in ('public','private') and proname in ('book_class','cancel_booking','join_class_waitlist','leave_class_waitlist','promote_class_waitlist','approve_payment','member_payment_status')`);
    expect(new Set(f.rows.map((r) => r.proname)).size).toBe(7);
  });
});

describe('booking capacity', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => { await seedTwoGyms(db); });

  it('books members until the class is full, then refuses (never more bookings than seats)', async () => {
    const c = await createClass(db, 2);
    expect((await book(U.m1, c)).status).toBe('success');
    expect((await book(U.m2, c)).status).toBe('success');
    const full = await book(U.m3, c);
    expect(full).toMatchObject({ status: 'error', message: 'Class is full.' });
    expect(await bookingUsers(c)).toEqual([U.m1, U.m2]);
  });

  it('a 1-seat class is taken by the first member only', async () => {
    const c = await createClass(db, 1);
    const results = [];
    for (const m of [U.m1, U.m2, U.m3, U.m4]) results.push((await book(m, c)).status);
    expect(results).toEqual(['success', 'error', 'error', 'error']);
    expect((await db.query(`select count(*)::int n from bookings where class_id=$1`, [c])).rows[0]).toEqual({ n: 1 });
  });

  it('booking twice is refused ("Already booked.") and keeps one row', async () => {
    const c = await createClass(db, 5);
    await book(U.m1, c);
    expect(await book(U.m1, c)).toMatchObject({ status: 'error', message: 'Already booked.' });
    expect(await bookingUsers(c)).toEqual([U.m1]);
  });

  it('guest athletes count toward capacity in book_class', async () => {
    const c = await createClass(db, 2);
    await db.query(`insert into guest_athletes (id, tenant_id, full_name) values ('00000000-0000-4000-8000-0000000000f1', $1, 'Guest')`, [T1]);
    await db.query(`insert into guest_bookings (tenant_id, class_id, guest_athlete_id) values ($1,$2,'00000000-0000-4000-8000-0000000000f1')`, [T1, c]);
    expect((await book(U.m1, c)).status).toBe('success');
    expect(await book(U.m2, c)).toMatchObject({ status: 'error', message: 'Class is full.' });
    expect((await db.query<{ n: number }>(`select public.class_active_occupancy($1) n`, [c])).rows[0].n).toBe(2);
  });

  it('a member with no plan is blocked from booking (blocked_overdue)', async () => {
    const c = await createClass(db, 5);
    await db.query(`update profiles set plan = null where id = $1`, [U.m1]);
    const r = await book(U.m1, c);
    expect(r).toMatchObject({ status: 'error', code: 'blocked_overdue' });
    expect(await bookingUsers(c)).toEqual([]);
  });

  it('a member whose plan renew date has passed is blocked from booking', async () => {
    const c = await createClass(db, 5);
    await db.query(`update profiles set plan_period_start = now() - interval '10 days' where id = $1`, [U.m1]);
    expect(await book(U.m1, c)).toMatchObject({ status: 'error', code: 'blocked_overdue' });
  });

  it('a class that already started cannot be booked', async () => {
    const c = await createClass(db, 5, T1, -2);
    expect(await book(U.m1, c)).toMatchObject({ status: 'error', message: 'You cannot book a class that has already started.' });
  });

  it('booking needs a logged-in caller', async () => {
    const c = await createClass(db, 5);
    const r = await as(db, null, async () => (await db.query<{ r: Row }>(`select private.book_class($1) as r`, [c]).catch((e: Error) => ({ rows: [{ r: { status: 'error', message: e.message } }] }))).rows[0].r);
    expect(r.status).toBe('error');
    expect(await bookingUsers(c)).toEqual([]);
  });

  it('a member of another gym cannot book this gym\'s class', async () => {
    const c = await createClass(db, 5);
    // member_payment_status raises "Tenant mismatch" inside the RPC, so the call errors out.
    await expect(book(U.member2, c)).rejects.toThrow(/Tenant mismatch/);
    expect(await bookingUsers(c)).toEqual([]);
  });

  it('booking a non-existent class returns "Class not found."', async () => {
    expect(await book(U.m1, '00000000-0000-4000-8000-00000000dead')).toMatchObject({ status: 'error', message: 'Class not found.' });
  });
});

describe('cancel and waitlist promotion', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => { await seedTwoGyms(db); });

  it('cancel removes the booking and frees the seat', async () => {
    const c = await createClass(db, 1);
    await book(U.m1, c);
    expect(await cancel(U.m1, c)).toMatchObject({ status: 'success' });
    expect(await bookingUsers(c)).toEqual([]);
    expect((await book(U.m2, c)).status).toBe('success');
  });

  it('cancelling a class you are not booked in returns an error and changes nothing', async () => {
    const c = await createClass(db, 2);
    await book(U.m1, c);
    expect(await cancel(U.m2, c)).toMatchObject({ status: 'error', message: 'Booking not found or could not be cancelled.' });
    expect(await bookingUsers(c)).toEqual([U.m1]);
  });

  it('cancel is refused inside the cancel window (default 60 minutes before class)', async () => {
    const c = await createClass(db, 2, T1, 30);
    await book(U.m1, c);
    await db.query(`update classes set start_time = now() + interval '30 minutes', end_time = now() + interval '90 minutes' where id = $1`, [c]);
    expect(await cancel(U.m1, c)).toMatchObject({ status: 'error', message: 'Cancellations are only allowed up to 60 minutes before class.' });
    expect(await bookingUsers(c)).toEqual([U.m1]);
  });

  it('cancel honours a gym-configured cancel window', async () => {
    const c = await createClass(db, 2, T1, 3);
    await db.query(`update tenants set settings = jsonb_build_object('booking', jsonb_build_object('cancelClosesMinutesBefore', 240)) where id = $1`, [T1]);
    await book(U.m1, c);
    expect(await cancel(U.m1, c)).toMatchObject({ status: 'error' });
    await db.query(`update tenants set settings = '{}' where id = $1`, [T1]);
    expect(await cancel(U.m1, c)).toMatchObject({ status: 'success' });
  });

  it('a member of another gym cannot cancel this gym\'s booking (class not found for them)', async () => {
    const c = await createClass(db, 2);
    await book(U.m1, c);
    expect(await cancel(U.member2, c)).toMatchObject({ status: 'error', message: 'Class not found.' });
    expect(await bookingUsers(c)).toEqual([U.m1]);
  });

  it('a full class puts the next member on the waitlist, with a queue position', async () => {
    const c = await createClass(db, 1);
    await book(U.m1, c);
    expect(await join(U.m2, c)).toMatchObject({ status: 'success', action: 'waitlisted', position: 1 });
    expect(await join(U.m3, c)).toMatchObject({ status: 'success', action: 'waitlisted', position: 2 });
    expect(await join(U.m2, c)).toMatchObject({ action: 'waitlisted', message: 'You are already on the waitlist.', position: 1 });
    expect(await bookingUsers(c)).toEqual([U.m1]);
  });

  it('joining the waitlist of a class with a free seat just books the member', async () => {
    const c = await createClass(db, 2);
    expect(await join(U.m1, c)).toMatchObject({ status: 'success', action: 'booked' });
    expect(await bookingUsers(c)).toEqual([U.m1]);
  });

  it('cancelling promotes the first person on the waitlist (FIFO) into the freed seat', async () => {
    const c = await createClass(db, 1);
    await book(U.m1, c);
    await join(U.m2, c);
    await join(U.m3, c);
    await cancel(U.m1, c);
    expect(await bookingUsers(c)).toEqual([U.m2]);
    expect((await waitlist(c, U.m2)).status).toBe('promoted');
    expect((await waitlist(c, U.m3)).status).toBe('active');
  });

  it('a second cancel promotes the next person; the seat count never exceeds capacity', async () => {
    const c = await createClass(db, 1);
    await book(U.m1, c);
    await join(U.m2, c);
    await join(U.m3, c);
    await cancel(U.m1, c);
    await cancel(U.m2, c);
    expect(await bookingUsers(c)).toEqual([U.m3]);
    expect((await db.query<{ n: number }>(`select public.class_active_occupancy($1) n`, [c])).rows[0].n).toBeLessThanOrEqual(1);
  });

  it('promotion skips and marks "ineligible" a waitlisted member who has become overdue', async () => {
    const c = await createClass(db, 1);
    await book(U.m1, c);
    await join(U.m2, c);
    await join(U.m3, c);
    await db.query(`update profiles set plan_period_start = now() - interval '10 days' where id = $1`, [U.m2]);
    await cancel(U.m1, c);
    expect(await bookingUsers(c)).toEqual([U.m3]);
    expect(await waitlist(c, U.m2)).toMatchObject({ status: 'ineligible', status_reason: 'blocked_overdue' });
  });

  it('promoting one waitlisted member fills one seat only, even with several waiting', async () => {
    const c = await createClass(db, 2);
    await book(U.m1, c);
    await book(U.m2, c);
    await join(U.m3, c);
    await join(U.m4, c);
    await cancel(U.m1, c);
    expect(await bookingUsers(c)).toEqual([U.m2, U.m3]);
    expect((await waitlist(c, U.m4)).status).toBe('active');
  });

  it('a member who leaves the waitlist is not promoted', async () => {
    const c = await createClass(db, 1);
    await book(U.m1, c);
    await join(U.m2, c);
    await join(U.m3, c);
    expect(await leave(U.m2, c)).toMatchObject({ status: 'success' });
    expect(await leave(U.m2, c)).toMatchObject({ status: 'error', message: 'Active waitlist entry not found.' });
    await cancel(U.m1, c);
    expect(await bookingUsers(c)).toEqual([U.m3]);
    expect((await waitlist(c, U.m2)).status).toBe('cancelled');
  });

  it('raising the class capacity promotes waiting members into the new seats', async () => {
    const c = await createClass(db, 1);
    await book(U.m1, c);
    await join(U.m2, c);
    await join(U.m3, c);
    await as(db, U.coach1, () => db.query(`update classes set max_capacity = 3 where id = $1`, [c]));
    expect(await bookingUsers(c)).toEqual([U.m1, U.m2, U.m3]);
  });

  it('promotion also enqueues a notification for the promoted member (outbox row + a stubbed drain call, no real push)', async () => {
    const c = await createClass(db, 1);
    await book(U.m1, c);
    await join(U.m2, c);
    await cancel(U.m1, c);
    const n = await db.query<{ n: number }>(`select count(*)::int n from notification_outbox`);
    expect(n.rows[0].n).toBeGreaterThan(0);
    const calls = await db.query<{ url: string }>(`select url from net.calls`);
    expect(calls.rows.length).toBe(n.rows[0].n);
    expect(calls.rows[0].url).toBe('https://hq.getwodus.com/api/admin/cron/notifications');
  });

  it('leave_class_waitlist for a class of another gym finds nothing', async () => {
    const c = await createClass(db, 1);
    await book(U.m1, c);
    await join(U.m2, c);
    expect(await leave(U.member2, c)).toMatchObject({ status: 'error' });
    expect((await waitlist(c, U.m2)).status).toBe('active');
  });
});

describe('waitlist join counts guests like book_class (migration 20261201180000_waitlist_join_counts_guests.sql)', () => {
  // Bug found by these tests: private.join_class_waitlist counted only member bookings, so when guests held the
  // remaining seats a member who joined the waitlist was booked straight in (3 people in a 2-seat class).
  // The snapshot is production as of 2026-11-30 (still buggy). This block applies the fix migration to the
  // in-memory PGlite copy only, then checks the correct behaviour. Re-applying it after production has it is harmless.
  const MIGRATION = readFileSync(new URL('../../supabase/migrations/20261201180000_waitlist_join_counts_guests.sql', import.meta.url), 'utf8');
  const GUEST = '00000000-0000-4000-8000-0000000000f1';
  const addGuest = async (classId: string, status = 'booked') => {
    await db.query(`insert into guest_athletes (id, tenant_id, full_name) values ($1, $2, 'Guest') on conflict do nothing`, [GUEST, T1]);
    await db.query(`insert into guest_bookings (tenant_id, class_id, guest_athlete_id, status) values ($1,$2,$3,$4)`, [T1, classId, GUEST, status]);
  };
  const occupancy = async (c: string) => (await db.query<{ n: number }>(`select public.class_active_occupancy($1) n`, [c])).rows[0].n;

  beforeAll(async () => {
    db = await loadProdDb();
    await db.exec(MIGRATION);
  }, 120000);
  beforeEach(async () => { await seedTwoGyms(db); });

  it('waitlists (does not book) a member when a guest holds the last seat, and the class stays within capacity', async () => {
    const c = await createClass(db, 2);
    await addGuest(c);
    await book(U.m1, c); // 1 guest + 1 member = 2 of 2 seats
    expect(await join(U.m2, c)).toMatchObject({ status: 'success', action: 'waitlisted', position: 1 });
    expect(await occupancy(c)).toBe(2);
    expect(await bookingUsers(c)).toEqual([U.m1]);
    expect((await waitlist(c, U.m2)).status).toBe('active');
  });

  it('still books the member when guests leave a seat free', async () => {
    const c = await createClass(db, 3);
    await addGuest(c);
    await book(U.m1, c);
    expect(await join(U.m2, c)).toMatchObject({ status: 'success', action: 'booked' });
    expect(await occupancy(c)).toBe(3);
  });

  it('a guest with status no_show or cancelled does not hold a seat', async () => {
    const c = await createClass(db, 1);
    await addGuest(c, 'no_show');
    expect(await join(U.m1, c)).toMatchObject({ status: 'success', action: 'booked' });
  });

  it('a member booking marked no_show no longer blocks a seat (it is not an active seat in book_class either)', async () => {
    const c = await createClass(db, 1);
    await book(U.m1, c);
    await db.query(`update bookings set status = 'no_show' where user_id = $1 and class_id = $2`, [U.m1, c]);
    expect(await occupancy(c)).toBe(0);
    expect(await join(U.m2, c)).toMatchObject({ status: 'success', action: 'booked' });
  });

  it('a guest-held seat that frees up promotes the waitlisted member', async () => {
    const c = await createClass(db, 2);
    await addGuest(c);
    await book(U.m1, c);
    await join(U.m2, c);
    await cancel(U.m1, c);
    expect(await bookingUsers(c)).toEqual([U.m2]);
    expect((await waitlist(c, U.m2)).status).toBe('promoted');
  });

  it('keeps the old rules: already booked, already waitlisted, overdue, other gym', async () => {
    const c = await createClass(db, 1);
    await book(U.m1, c);
    expect(await join(U.m1, c)).toMatchObject({ status: 'error', message: 'Already booked.' });
    await join(U.m2, c);
    expect(await join(U.m2, c)).toMatchObject({ action: 'waitlisted', message: 'You are already on the waitlist.' });
    await db.query(`update profiles set plan_period_start = now() - interval '10 days' where id = $1`, [U.m3]);
    expect(await join(U.m3, c)).toMatchObject({ status: 'error', code: 'blocked_overdue' });
    await expect(join(U.member2, c)).rejects.toThrow(/Tenant mismatch/);
  });

  it('keeps grants and wrapper: authenticated can call public.join_class_waitlist, anon cannot, private stays unreachable for anon', async () => {
    const priv = (role: string) => db.query<{ ok: boolean }>(`select has_function_privilege($1, 'private.join_class_waitlist(uuid)', 'execute') ok`, [role]);
    const pub = (role: string) => db.query<{ ok: boolean }>(`select has_function_privilege($1, 'public.join_class_waitlist(uuid)', 'execute') ok`, [role]);
    expect((await priv('authenticated')).rows[0].ok).toBe(true);
    expect((await priv('anon')).rows[0].ok).toBe(false);
    expect((await pub('authenticated')).rows[0].ok).toBe(true);
    expect((await pub('service_role')).rows[0].ok).toBe(true);
    expect((await pub('anon')).rows[0].ok).toBe(false);
  });

  it('the UNDO block at the bottom of the migration restores the old behaviour exactly (guests ignored again)', async () => {
    const undo = MIGRATION.split('\n')
      .slice(MIGRATION.split('\n').findIndex((l) => l.startsWith('-- UNDO')) + 2)
      .filter((l) => l.startsWith('--'))
      .map((l) => l.replace(/^-- ?/, ''))
      .join('\n');
    expect(undo).toContain('CREATE OR REPLACE FUNCTION private.join_class_waitlist');
    await db.exec(undo);
    try {
      const c = await createClass(db, 2);
      await addGuest(c);
      await book(U.m1, c);
      expect(await join(U.m2, c)).toMatchObject({ action: 'booked' }); // the bug is back
      expect(await occupancy(c)).toBe(3);
    } finally {
      await db.exec(MIGRATION);
    }
  });
});

describe('approve_payment on the production schema (period advances)', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => { await seedTwoGyms(db); });

  const addPending = async (member: string, tenant: string, amount = 50) =>
    (await db.query<{ id: string }>(`insert into payments (user_id, tenant_id, amount, status, reference_currency_amount, plan_period_start) values ($1,$2,$3,'pending',$3,(select plan_period_start from profiles where id=$1)) returning id`, [member, tenant, amount])).rows[0].id;

  it('an admin approving a full payment keeps the member solvent and moves the renew date forward', async () => {
    await db.query(`update profiles set plan_period_start = now() - interval '2 days', is_solvent = false where id = $1`, [U.m1]);
    const pid = await addPending(U.m1, T1);
    const before = (await db.query<{ ps: string }>(`select plan_period_start::text ps from profiles where id=$1`, [U.m1])).rows[0].ps;
    const res = await as(db, U.admin1, async () => (await db.query<{ r: Row }>(`select public.approve_payment($1) r`, [pid])).rows[0].r);
    expect(res).toMatchObject({ status: 'approved', activated: true });
    const after = (await db.query<{ ps: string; s: boolean }>(`select plan_period_start::text ps, is_solvent s from profiles where id=$1`, [U.m1])).rows[0];
    expect(after.s).toBe(true);
    expect(new Date(after.ps).getTime()).toBeGreaterThan(new Date(before).getTime());
  });

  it('a coach cannot call approve_payment, and another gym\'s admin cannot either', async () => {
    const pid = await addPending(U.m1, T1);
    await expect(as(db, U.coach1, () => db.query(`select public.approve_payment($1)`, [pid]))).rejects.toThrow();
    await expect(as(db, U.admin2, () => db.query(`select public.approve_payment($1)`, [pid]))).rejects.toThrow();
    expect((await db.query<{ status: string }>(`select status from payments where id=$1`, [pid])).rows[0].status).toBe('pending');
  });
});
