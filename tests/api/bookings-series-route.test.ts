// /api/admin/bookings/series ("book every week" from Check-in): preview, commit and clear, run end to
// end through the real route handlers on the production schema (PGlite). Unit tests for the matching
// rules themselves are in tests/booking-series.test.ts; this file checks the route around them:
// gym isolation, capacity, idempotency, waitlist cleanup, plan warnings and the DELETE side.
import { afterEach, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest';
import { loadProdDb, seedTwoGyms, asOwner, T1, T2, PLAN1, U, type ProdDb } from '../sql/helpers/prod-db';
import { serviceClient, settled } from './helpers/pg-supabase';
import { routeEnv, adminOfGym1, notLoggedIn, call } from './helpers/route-env';
import { getGymDateFromIso, weekdayIndex } from '@/lib/utils/date';

vi.mock('@/lib/supabase-admin', async () => {
  const { routeEnv } = await import('./helpers/route-env');
  return { supabaseAdmin: new Proxy({}, { get: (_t, p) => (routeEnv.admin as never)[p] }) };
});
vi.mock('@/lib/require-staff-api', async () => {
  const { routeEnv } = await import('./helpers/route-env');
  return { requireStaffApi: async () => routeEnv.staff };
});

import { POST, DELETE } from '@/app/api/admin/bookings/series/route';

const TZ = 'America/Caracas';
let db: ProdDb;

/** Weekly classes of one type at the same local time, the first one 2 days from now. Returns ids oldest first. */
async function weeklyClasses(count: number, seats = 5, tenant = T1, type = 'WOD') {
  const ids: string[] = [];
  for (let k = 0; k < count; k++) {
    const r = await db.query<{ id: string }>(
      `insert into classes (start_time, end_time, max_capacity, tenant_id, class_type)
       values (date_trunc('hour', now()) + interval '2 days' + make_interval(days => $1),
               date_trunc('hour', now()) + interval '2 days 1 hour' + make_interval(days => $1), $2, $3, $4) returning id`,
      [k * 7, seats, tenant, type],
    );
    ids.push(r.rows[0].id);
  }
  return ids;
}
async function seriesArgs(ids: string[]) {
  const first = (await db.query<{ s: string }>(`select start_time::text s from classes where id = $1`, [ids[0]])).rows[0].s;
  const last = (await db.query<{ s: string }>(`select start_time::text s from classes where id = $1`, [ids[ids.length - 1]])).rows[0].s;
  const toIso = (s: string) => new Date(s).toISOString();
  return {
    classId: ids[0],
    weekdays: [weekdayIndex(getGymDateFromIso(toIso(first), TZ))],
    untilDate: getGymDateFromIso(toIso(last), TZ),
  };
}
const bookedClassIds = async (user: string) =>
  (await db.query<{ class_id: string }>(`select class_id from bookings where user_id = $1 order by created_at, class_id`, [user])).rows.map((r) => r.class_id);
const insertBooking = async (user: string, classId: string, status = 'booked', tenant = T1) =>
  (await db.query<{ id: string }>(`insert into bookings (class_id, user_id, status, tenant_id) values ($1,$2,$3,$4) returning id`, [classId, user, status, tenant])).rows[0].id;

beforeAll(async () => { db = await loadProdDb(); }, 120000);
beforeEach(async () => {
  await seedTwoGyms(db);
  routeEnv.admin = serviceClient(db);
  routeEnv.staff = adminOfGym1();
  vi.spyOn(console, 'error').mockImplementation(() => {});
});
afterEach(async () => { await settled(db); vi.restoreAllMocks(); await asOwner(db); });

describe('POST /api/admin/bookings/series', () => {
  it('preview lists every weekly class as "book" and writes nothing', async () => {
    const ids = await weeklyClasses(4);
    const res = await call(POST, { ...(await seriesArgs(ids)), userIds: [U.m1] });
    expect(res.status).toBe(200);
    expect(res.json.booked).toBe(0);
    expect(res.json.athletes[0].items.map((i: { classId: string; status: string }) => [i.classId, i.status]))
      .toEqual(ids.map((id) => [id, 'book']));
    expect(await bookedClassIds(U.m1)).toEqual([]);
  });

  it('commit books the athlete into each class of the series, in this gym, as "booked"', async () => {
    const ids = await weeklyClasses(4);
    const res = await call(POST, { ...(await seriesArgs(ids)), userIds: [U.m1], commit: true });
    expect(res.status).toBe(200);
    expect(res.json.booked).toBe(4);
    expect(res.json.athletes[0].booked).toBe(4);
    expect([...(await bookedClassIds(U.m1))].sort()).toEqual([...ids].sort());
    const rows = await db.query(`select distinct status, tenant_id from bookings where user_id = $1`, [U.m1]);
    expect(rows.rows).toEqual([{ status: 'booked', tenant_id: T1 }]);
  });

  it('is idempotent: committing again books nothing and reports "already_booked"', async () => {
    const ids = await weeklyClasses(3);
    const args = { ...(await seriesArgs(ids)), userIds: [U.m1], commit: true };
    await call(POST, args);
    const again = await call(POST, args);
    expect(again.json.booked).toBe(0);
    expect(again.json.athletes[0].items.map((i: { status: string }) => i.status)).toEqual(['already_booked', 'already_booked', 'already_booked']);
    expect(await bookedClassIds(U.m1)).toHaveLength(3);
  });

  it('only books the chosen weekdays (the anchor is always included)', async () => {
    const ids = await weeklyClasses(4);
    const args = await seriesArgs(ids);
    const otherDay = (args.weekdays[0] + 1) % 7;
    const res = await call(POST, { ...args, weekdays: [otherDay], userIds: [U.m1], commit: true });
    expect(res.json.booked).toBe(1);
    expect(await bookedClassIds(U.m1)).toEqual([ids[0]]);
  });

  it('stops at the end date', async () => {
    const ids = await weeklyClasses(4);
    const args = await seriesArgs(ids);
    const second = (await db.query<{ s: string }>(`select start_time::text s from classes where id = $1`, [ids[1]])).rows[0].s;
    const untilDate = getGymDateFromIso(new Date(second).toISOString(), TZ);
    const res = await call(POST, { ...args, untilDate, userIds: [U.m1], commit: true });
    expect(res.json.booked).toBe(2);
    expect([...(await bookedClassIds(U.m1))].sort()).toEqual([ids[0], ids[1]].sort());
  });

  it('skips a cancelled class in the middle of the series', async () => {
    const ids = await weeklyClasses(4);
    await db.query(`update classes set is_cancelled = true where id = $1`, [ids[2]]);
    const res = await call(POST, { ...(await seriesArgs(ids)), userIds: [U.m1], commit: true });
    expect(res.json.booked).toBe(3);
    expect(await bookedClassIds(U.m1)).not.toContain(ids[2]);
  });

  it('does not overbook: a full class is reported "full" and gets no booking', async () => {
    const ids = await weeklyClasses(3, 1);
    await insertBooking(U.m2, ids[1]);
    const res = await call(POST, { ...(await seriesArgs(ids)), userIds: [U.m1], commit: true });
    expect(res.json.athletes[0].items.map((i: { status: string }) => i.status)).toEqual(['book', 'full', 'book']);
    expect(res.json.booked).toBe(2);
    const counts = await db.query<{ n: number }>(`select count(*)::int n from bookings where class_id = $1`, [ids[1]]);
    expect(counts.rows[0].n).toBe(1);
  });

  it('guests count toward capacity', async () => {
    const ids = await weeklyClasses(2, 1);
    await db.query(`insert into guest_athletes (id, tenant_id, full_name) values ('00000000-0000-4000-8000-0000000000f1', $1, 'Guest')`, [T1]);
    await db.query(`insert into guest_bookings (tenant_id, class_id, guest_athlete_id) values ($1,$2,'00000000-0000-4000-8000-0000000000f1')`, [T1, ids[0]]);
    const res = await call(POST, { ...(await seriesArgs(ids)), userIds: [U.m1], commit: true });
    expect(res.json.athletes[0].items.map((i: { status: string }) => i.status)).toEqual(['full', 'book']);
  });

  it('several athletes: the last seat goes to the first athlete picked', async () => {
    const ids = await weeklyClasses(2, 1);
    const res = await call(POST, { ...(await seriesArgs(ids)), userIds: [U.m1, U.m2], commit: true });
    const byUser = Object.fromEntries(res.json.athletes.map((a: { userId: string; items: { status: string }[] }) => [a.userId, a.items.map((i) => i.status)]));
    expect(byUser[U.m1]).toEqual(['book', 'book']);
    expect(byUser[U.m2]).toEqual(['full', 'full']);
    expect(res.json.booked).toBe(2);
  });

  it('ends the athlete\'s active waitlist spot for each class it books (like book_class)', async () => {
    const ids = await weeklyClasses(2);
    await db.query(`insert into class_waitlist (tenant_id, class_id, user_id, status) values ($1,$2,$3,'active')`, [T1, ids[0], U.m1]);
    await call(POST, { ...(await seriesArgs(ids)), userIds: [U.m1], commit: true });
    const wl = await db.query<{ status: string }>(`select status from class_waitlist where class_id = $1 and user_id = $2`, [ids[0], U.m1]);
    expect(wl.rows[0].status).toBe('promoted');
  });

  it('flags an overdue athlete (overdue: true) but staff can still book them', async () => {
    const ids = await weeklyClasses(2);
    await db.query(`update profiles set plan_period_start = now() - interval '10 days' where id = $1`, [U.m1]);
    const res = await call(POST, { ...(await seriesArgs(ids)), userIds: [U.m1], commit: true });
    expect(res.json.athletes[0].overdue).toBe(true);
    expect(res.json.booked).toBe(2);
  });

  it('warns (without blocking) when the series goes over a weekly plan limit', async () => {
    const ids = await weeklyClasses(3);
    await db.query(`update membership_plans set limit_type = 'weekly', weekly_limit = 1 where id = $1`, [PLAN1]);
    // One extra class in the same week as the first one already uses the weekly allowance.
    const [extra] = await db.query<{ id: string }>(
      `insert into classes (start_time, end_time, max_capacity, tenant_id, class_type)
       values (date_trunc('hour', now()) + interval '2 days 3 hours', date_trunc('hour', now()) + interval '2 days 4 hours', 5, $1, 'Open Box') returning id`, [T1]).then((r) => r.rows);
    await insertBooking(U.m1, extra.id);
    const res = await call(POST, { ...(await seriesArgs(ids)), userIds: [U.m1] });
    expect(res.json.athletes[0].planWarning).toMatchObject({ kind: 'weekly', limit: 1 });
    expect(res.json.athletes[0].planWarning.weeksOver).toBeGreaterThanOrEqual(1);
    const committed = await call(POST, { ...(await seriesArgs(ids)), userIds: [U.m1], commit: true });
    expect(committed.json.booked).toBe(3);
  });

  it('refuses a class of another gym (404), an athlete of another gym (404) and writes nothing', async () => {
    const mine = await weeklyClasses(2);
    const theirs = await weeklyClasses(2, 5, T2);
    expect((await call(POST, { ...(await seriesArgs(theirs)), userIds: [U.m1], commit: true })).status).toBe(404);
    expect((await call(POST, { ...(await seriesArgs(mine)), userIds: [U.member2], commit: true })).status).toBe(404);
    expect((await call(POST, { ...(await seriesArgs(mine)), userIds: [U.m1, U.member2], commit: true })).status).toBe(404);
    expect((await db.query(`select count(*)::int n from bookings`)).rows[0]).toEqual({ n: 0 });
  });

  it('validates the input: missing fields, no athletes, bad date, too many athletes, end date out of range', async () => {
    const ids = await weeklyClasses(2);
    const ok = await seriesArgs(ids);
    expect((await call(POST, {})).status).toBe(400);
    expect((await call(POST, { ...ok, userIds: [] })).status).toBe(400);
    expect((await call(POST, { ...ok, userIds: [U.m1], untilDate: 'tomorrow' })).status).toBe(400);
    expect((await call(POST, { ...ok, userIds: [U.m1], weekdays: [] })).status).toBe(400);
    const many = Array.from({ length: 11 }, (_, i) => `00000000-0000-4000-8000-00000000${String(i).padStart(4, '0')}`);
    expect((await call(POST, { ...ok, userIds: many })).status).toBe(400);
    expect((await call(POST, { ...ok, userIds: [U.m1], untilDate: '2020-01-01' })).status).toBe(400);
    expect((await call(POST, { ...ok, userIds: [U.m1], untilDate: '2099-01-01' })).status).toBe(400);
  });

  it('needs a logged-in staff member (401) with a gym (400)', async () => {
    const ids = await weeklyClasses(1);
    const args = { ...(await seriesArgs(ids)), userIds: [U.m1] };
    routeEnv.staff = notLoggedIn();
    expect((await call(POST, args)).status).toBe(401);
    routeEnv.staff = { ...adminOfGym1(), profile: { role: 'admin', tenant_id: null } } as never;
    expect((await call(POST, args)).status).toBe(400);
  });

  // BUG (minor, kept as it.fails): an id that is not a UUID makes Postgres throw, and the route answers 500
  // "Internal Server Error" instead of a 4xx. Flip to `it` once ids are validated.
  it.fails('answers 4xx (not 500) for an id that is not a UUID', async () => {
    const ids = await weeklyClasses(1);
    const res = await call(POST, { ...(await seriesArgs(ids)), classId: 'not-a-uuid', userIds: [U.m1] });
    expect(res.status).toBeLessThan(500);
  });
});

describe('DELETE /api/admin/bookings/series (clear an athlete from the following weeks)', () => {
  async function bookedSeries(count = 4) {
    const ids = await weeklyClasses(count);
    const args = await seriesArgs(ids);
    await call(POST, { ...args, userIds: [U.m1], commit: true });
    const first = (await db.query<{ id: string }>(`select id from bookings where user_id = $1 and class_id = $2`, [U.m1, ids[0]])).rows[0].id;
    return { ids, weekdays: args.weekdays, bookingId: first };
  }

  it('preview lists the athlete\'s booking and the following weeks and removes nothing', async () => {
    const { ids, weekdays, bookingId } = await bookedSeries();
    const res = await call(DELETE, { bookingId, weekdays }, 'DELETE');
    expect(res.status).toBe(200);
    expect(res.json.removed).toBe(0);
    expect(res.json.items.map((i: { classId: string }) => i.classId)).toEqual(ids);
    expect(await bookedClassIds(U.m1)).toHaveLength(4);
  });

  it('commit removes them all', async () => {
    const { weekdays, bookingId } = await bookedSeries();
    const res = await call(DELETE, { bookingId, weekdays, commit: true }, 'DELETE');
    expect(res.json.removed).toBe(4);
    expect(await bookedClassIds(U.m1)).toEqual([]);
  });

  it('keeps attended and no-show history of later weeks, and other athletes\' bookings', async () => {
    const { ids, weekdays, bookingId } = await bookedSeries();
    await db.query(`update bookings set status = 'attended' where user_id = $1 and class_id = $2`, [U.m1, ids[1]]);
    await insertBooking(U.m2, ids[2]);
    const res = await call(DELETE, { bookingId, weekdays, commit: true }, 'DELETE');
    expect(res.json.removed).toBe(3);
    expect(await bookedClassIds(U.m1)).toEqual([ids[1]]);
    expect(await bookedClassIds(U.m2)).toEqual([ids[2]]);
  });

  it('a seat freed by clearing the series goes to the first athlete on the waitlist', async () => {
    const ids = await weeklyClasses(2, 1);
    const args = await seriesArgs(ids);
    await call(POST, { ...args, userIds: [U.m1], commit: true });
    await db.query(`insert into class_waitlist (tenant_id, class_id, user_id, status) values ($1,$2,$3,'active')`, [T1, ids[1], U.m2]);
    const bookingId = (await db.query<{ id: string }>(`select id from bookings where user_id=$1 and class_id=$2`, [U.m1, ids[0]])).rows[0].id;
    await call(DELETE, { bookingId, weekdays: args.weekdays, commit: true }, 'DELETE');
    expect(await bookedClassIds(U.m2)).toEqual([ids[1]]);
  });

  it('a booking of another gym is "not found" (404) and survives', async () => {
    const theirs = await weeklyClasses(1, 5, T2);
    const id = await insertBooking(U.member2, theirs[0], 'booked', T2);
    expect((await call(DELETE, { bookingId: id, weekdays: [0, 1, 2, 3, 4, 5, 6], commit: true }, 'DELETE')).status).toBe(404);
    expect(await bookedClassIds(U.member2)).toEqual([theirs[0]]);
  });

  it('validates the input (400) and needs a login (401)', async () => {
    expect((await call(DELETE, { weekdays: [1] }, 'DELETE')).status).toBe(400);
    expect((await call(DELETE, { bookingId: 'x', weekdays: [] }, 'DELETE')).status).toBe(400);
    routeEnv.staff = notLoggedIn();
    expect((await call(DELETE, { bookingId: 'x', weekdays: [1] }, 'DELETE')).status).toBe(401);
  });

  // BUG (minor, kept as it.fails): the anchor booking is always removed, even when it is already
  // "attended", so clearing a series from a past/ongoing class erases that athlete's attendance (it feeds
  // streaks). Later weeks keep their attended rows; only the anchor does not. Flip to `it` when fixed.
  it.fails('keeps an attended anchor booking (attendance history) when clearing the series', async () => {
    const { ids, weekdays, bookingId } = await bookedSeries(2);
    await db.query(`update bookings set status = 'attended' where id = $1`, [bookingId]);
    await call(DELETE, { bookingId, weekdays, commit: true }, 'DELETE');
    expect(await bookedClassIds(U.m1)).toEqual([ids[0]]);
  });

  // BUG (minor, kept as it.fails): a booking id that is not a UUID makes Postgres throw -> 500.
  it.fails('answers 4xx (not 500) for a booking id that is not a UUID', async () => {
    const res = await call(DELETE, { bookingId: 'not-a-uuid', weekdays: [1] }, 'DELETE');
    expect(res.status).toBeLessThan(500);
  });
});
