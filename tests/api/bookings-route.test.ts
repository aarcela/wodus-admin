// /api/admin/bookings (staff book an athlete into a class, mark attended / no-show, remove a booking)
// run end to end: the real route handlers, the real production schema (PGlite), a service-role client.
// Only the login check is replaced; tests/api/require-staff-api.test.ts covers that one separately.
import { afterEach, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest';
import { loadProdDb, seedTwoGyms, createClass, asOwner, T1, T2, U, type ProdDb } from '../sql/helpers/prod-db';
import { serviceClient, userClient, settled } from './helpers/pg-supabase';
import { routeEnv, adminOfGym1, adminOfGym2, notLoggedIn, call } from './helpers/route-env';

vi.mock('@/lib/supabase-admin', async () => {
  const { routeEnv } = await import('./helpers/route-env');
  return { supabaseAdmin: new Proxy({}, { get: (_t, p) => (routeEnv.admin as never)[p] }) };
});
vi.mock('@/lib/require-staff-api', async () => {
  const { routeEnv } = await import('./helpers/route-env');
  return { requireStaffApi: async () => routeEnv.staff };
});

import { POST, PATCH, DELETE } from '@/app/api/admin/bookings/route';

let db: ProdDb;
const bookingRows = async (classId: string) =>
  (await db.query<{ id: string; user_id: string; status: string; tenant_id: string }>(
    `select id, user_id, status, tenant_id from bookings where class_id = $1 order by created_at, user_id`, [classId])).rows;

beforeAll(async () => { db = await loadProdDb(); }, 120000);
beforeEach(async () => {
  await seedTwoGyms(db);
  routeEnv.admin = serviceClient(db);
  routeEnv.staff = adminOfGym1();
  vi.spyOn(console, 'error').mockImplementation(() => {});
});

describe('POST /api/admin/bookings (staff book an athlete in)', () => {
  it('books the athlete, stamps the gym on the row and returns the athlete name', async () => {
    const c = await createClass(db, 5);
    const res = await call(POST, { classId: c, userId: U.m1 });
    expect(res.status).toBe(200);
    expect(res.json.booking).toMatchObject({ status: 'booked', profiles: { id: U.m1, full_name: 'Member 1' } });
    expect(await bookingRows(c)).toMatchObject([{ user_id: U.m1, status: 'booked', tenant_id: T1 }]);
  });

  it('refuses a second booking of the same athlete (409) and keeps one row', async () => {
    const c = await createClass(db, 5);
    await call(POST, { classId: c, userId: U.m1 });
    const again = await call(POST, { classId: c, userId: U.m1 });
    expect(again.status).toBe(409);
    expect(again.json.error).toMatch(/already booked/i);
    expect(await bookingRows(c)).toHaveLength(1);
  });

  it('refuses when the class is full (409), counting guests too, and never overbooks', async () => {
    const c = await createClass(db, 2);
    await db.query(`insert into guest_athletes (id, tenant_id, full_name) values ('00000000-0000-4000-8000-0000000000f1', $1, 'Guest')`, [T1]);
    await db.query(`insert into guest_bookings (tenant_id, class_id, guest_athlete_id) values ($1,$2,'00000000-0000-4000-8000-0000000000f1')`, [T1, c]);
    expect((await call(POST, { classId: c, userId: U.m1 })).status).toBe(200);
    const full = await call(POST, { classId: c, userId: U.m2 });
    expect(full.status).toBe(409);
    expect(full.json.error).toMatch(/full capacity/i);
    expect(await bookingRows(c)).toHaveLength(1);
  });

  it('a class of another gym is "not found" (404) and nothing is written', async () => {
    const otherClass = await createClass(db, 5, T2);
    const res = await call(POST, { classId: otherClass, userId: U.m1 });
    expect(res.status).toBe(404);
    expect(await bookingRows(otherClass)).toEqual([]);
  });

  it('an athlete of another gym is "not found" (404), even for a class of this gym', async () => {
    const c = await createClass(db, 5);
    const res = await call(POST, { classId: c, userId: U.member2 });
    expect(res.status).toBe(404);
    expect(await bookingRows(c)).toEqual([]);
  });

  it('validates the input (400) and the tenant context (400), and an unknown class is 404', async () => {
    expect((await call(POST, { classId: 'x' })).status).toBe(400);
    expect((await call(POST, { userId: U.m1 })).status).toBe(400);
    routeEnv.staff = { ...adminOfGym1(), profile: { role: 'admin', tenant_id: null } } as never;
    expect((await call(POST, { classId: 'x', userId: U.m1 })).status).toBe(400);
    routeEnv.staff = adminOfGym1();
    expect((await call(POST, { classId: '00000000-0000-4000-8000-00000000dead', userId: U.m1 })).status).toBe(404);
  });

  it('answers 401 when nobody is logged in and writes nothing', async () => {
    const c = await createClass(db, 5);
    routeEnv.staff = notLoggedIn();
    expect((await call(POST, { classId: c, userId: U.m1 })).status).toBe(401);
    expect(await bookingRows(c)).toEqual([]);
  });

  it('staff can book an overdue athlete (the app only blocks the athlete\'s own booking)', async () => {
    const c = await createClass(db, 5);
    await db.query(`update profiles set plan_period_start = now() - interval '10 days' where id = $1`, [U.m1]);
    expect((await call(POST, { classId: c, userId: U.m1 })).status).toBe(200);
  });

  // BUG (low severity, kept as it.fails): book_class and the series route end the athlete's active waitlist
  // spot for the class when they get booked. This single-booking route does not, so an athlete that staff
  // book by hand stays "active" on that class's waitlist. Flip to `it` when the route is fixed.
  it.fails('ends the athlete\'s active waitlist spot for the class (like book_class and the series route do)', async () => {
    const c = await createClass(db, 5);
    await db.query(`insert into class_waitlist (tenant_id, class_id, user_id, status) values ($1,$2,$3,'active')`, [T1, c, U.m2]);
    expect((await call(POST, { classId: c, userId: U.m2 })).status).toBe(200);
    const wl = await db.query<{ status: string }>(`select status from class_waitlist where class_id=$1 and user_id=$2`, [c, U.m2]);
    expect(wl.rows[0].status).not.toBe('active');
  });
});

describe('PATCH /api/admin/bookings (attendance)', () => {
  const book = async (user: string, classId: string) =>
    (await db.query<{ id: string }>(`insert into bookings (class_id, user_id, status, tenant_id) values ($1,$2,'booked',$3) returning id`, [classId, user, T1])).rows[0].id;

  it('marks an athlete attended, and no_show', async () => {
    const c = await createClass(db, 5);
    const id = await book(U.m1, c);
    expect((await call(PATCH, { bookingId: id, status: 'attended' }, 'PATCH')).status).toBe(200);
    expect((await bookingRows(c))[0].status).toBe('attended');
    expect((await call(PATCH, { bookingId: id, status: 'no_show' }, 'PATCH')).status).toBe(200);
    expect((await bookingRows(c))[0].status).toBe('no_show');
  });

  it('check-in of an overdue athlete is blocked (409 blocked_overdue) unless staff override, which is logged', async () => {
    const c = await createClass(db, 5);
    const id = await book(U.m1, c);
    await db.query(`update profiles set plan_period_start = now() - interval '10 days' where id = $1`, [U.m1]);
    await db.query(`update tenants set settings = '{"overdue":{"checkinMode":"block"}}'::jsonb where id = $1`, [T1]);

    const blocked = await call(PATCH, { bookingId: id, status: 'attended' }, 'PATCH');
    expect(blocked.status).toBe(409);
    expect(blocked.json.code).toBe('blocked_overdue');
    expect((await bookingRows(c))[0].status).toBe('booked');

    const forced = await call(PATCH, { bookingId: id, status: 'attended', override: true }, 'PATCH');
    expect(forced.status).toBe(200);
    expect((await bookingRows(c))[0].status).toBe('attended');
    const log = await db.query(`select member_id, staff_id, tenant_id from checkin_overrides where booking_id = $1`, [id]);
    expect(log.rows).toEqual([{ member_id: U.m1, staff_id: U.admin1, tenant_id: T1 }]);
  });

  it('with the default "warn" check-in mode an overdue athlete is let in (200)', async () => {
    const c = await createClass(db, 5);
    const id = await book(U.m1, c);
    await db.query(`update profiles set plan_period_start = now() - interval '10 days' where id = $1`, [U.m1]);
    expect((await call(PATCH, { bookingId: id, status: 'attended' }, 'PATCH')).status).toBe(200);
  });

  it('cannot touch a booking of another gym (404) and leaves it as it was', async () => {
    const other = await createClass(db, 5, T2);
    const id = (await db.query<{ id: string }>(`insert into bookings (class_id, user_id, status, tenant_id) values ($1,$2,'booked',$3) returning id`, [other, U.member2, T2])).rows[0].id;
    expect((await call(PATCH, { bookingId: id, status: 'attended' }, 'PATCH')).status).toBe(404);
    expect((await bookingRows(other))[0].status).toBe('booked');
  });

  it('validates the input (400)', async () => {
    expect((await call(PATCH, { bookingId: 'x' }, 'PATCH')).status).toBe(400);
  });
});

describe('DELETE /api/admin/bookings (cancel an athlete\'s booking)', () => {
  it('removes the booking, frees the seat, and a waitlisted athlete is promoted into it', async () => {
    const c = await createClass(db, 1);
    const id = (await db.query<{ id: string }>(`insert into bookings (class_id, user_id, status, tenant_id) values ($1,$2,'booked',$3) returning id`, [c, U.m1, T1])).rows[0].id;
    await db.query(`insert into class_waitlist (tenant_id, class_id, user_id, status) values ($1,$2,$3,'active')`, [T1, c, U.m2]);
    const res = await call(DELETE, { bookingId: id }, 'DELETE');
    expect(res).toMatchObject({ status: 200, json: { success: true } });
    expect(await bookingRows(c)).toMatchObject([{ user_id: U.m2, status: 'booked' }]);
    expect((await db.query<{ status: string }>(`select status from class_waitlist where class_id=$1 and user_id=$2`, [c, U.m2])).rows[0].status).toBe('promoted');
  });

  it('full flow with the real waitlist RPC: the member joins a full class, staff remove the booked athlete, the member gets the seat', async () => {
    const c = await createClass(db, 1);
    const id = (await db.query<{ id: string }>(`insert into bookings (class_id, user_id, status, tenant_id) values ($1,$2,'booked',$3) returning id`, [c, U.m1, T1])).rows[0].id;
    const joined = await userClient(db, U.m2).rpc('join_class_waitlist', { class_row_id: c });
    expect(joined.data).toMatchObject({ status: 'success', action: 'waitlisted', position: 1 });
    expect((await call(DELETE, { bookingId: id }, 'DELETE')).status).toBe(200);
    expect(await bookingRows(c)).toMatchObject([{ user_id: U.m2, status: 'booked' }]);
  });

  it('needs a login (401) and a booking id (400)', async () => {
    expect((await call(DELETE, {}, 'DELETE')).status).toBe(400);
    routeEnv.staff = notLoggedIn();
    expect((await call(DELETE, { bookingId: 'x' }, 'DELETE')).status).toBe(401);
  });

  // The route deletes by id only, with the service role, so it ignores the staff member's gym.
  // A separate PR fixes this; flip `it.fails` to `it` there.
  it.fails('an admin of another gym cannot delete this gym\'s booking (cross-tenant delete)', async () => {
    const c = await createClass(db, 5);
    const id = (await db.query<{ id: string }>(`insert into bookings (class_id, user_id, status, tenant_id) values ($1,$2,'booked',$3) returning id`, [c, U.m1, T1])).rows[0].id;
    routeEnv.staff = adminOfGym2();
    await call(DELETE, { bookingId: id }, 'DELETE');
    expect(await bookingRows(c)).toHaveLength(1);
  });
});

afterEach(async () => { await settled(db); vi.restoreAllMocks(); await asOwner(db); });
