// Cross-gym (tenant) visibility under row level security, on the production schema snapshot in PGlite.
// Everything here is behaviour that is CORRECT today and must stay correct. Open holes are in
// security-known-issues.test.ts.
import { beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { type ProdDb, loadProdDb, seedTwoGyms, createClass, as, T1, T2, U } from './helpers/prod-db';

let db: ProdDb;
const ids = async (uid: string | null, sql: string, params: unknown[] = []) =>
  as(db, uid, async () => (await db.query<{ id: string }>(sql, params)).rows.map((r) => r.id).sort());

describe('tenant isolation under RLS', () => {
  let c1: string;
  let c2: string;
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => {
    await seedTwoGyms(db);
    c1 = await createClass(db, 5, T1);
    c2 = await createClass(db, 5, T2);
    await db.query(`insert into bookings (user_id, class_id, tenant_id) values ($1,$2,$3), ($4,$5,$6)`, [U.m1, c1, T1, U.member2, c2, T2]);
    await db.query(`insert into payments (user_id, tenant_id, amount, status) values ($1,$2,50,'pending'), ($3,$4,50,'pending'), ($5,$2,50,'pending')`, [U.m1, T1, U.member2, T2, U.m2]);
    await db.query(`insert into class_waitlist (tenant_id, class_id, user_id) values ($1,$2,$3)`, [T1, c1, U.m3]);
  });

  it('a member sees only their own gym\'s classes', async () => {
    expect(await ids(U.m1, `select id from classes`)).toEqual([c1]);
    expect(await ids(U.member2, `select id from classes`)).toEqual([c2]);
  });

  it('a member sees only their own gym\'s profiles (and never the other gym\'s)', async () => {
    const seen = await ids(U.m1, `select id from profiles`);
    expect(seen).toEqual([U.admin1, U.manager1, U.coach1, U.m1, U.m2, U.m3, U.m4].sort());
    expect(seen).not.toContain(U.admin2);
    expect(seen).not.toContain(U.member2);
  });

  it('a member sees only their own gym\'s bookings', async () => {
    expect((await ids(U.m1, `select user_id as id from bookings`))).toEqual([U.m1]);
    expect((await ids(U.member2, `select user_id as id from bookings`))).toEqual([U.member2]);
  });

  it('a member sees only their own payments, not other members\' in the same gym', async () => {
    expect(await ids(U.m1, `select user_id as id from payments`)).toEqual([U.m1]);
    expect(await ids(U.m2, `select user_id as id from payments`)).toEqual([U.m2]);
  });

  it('gym staff see every payment of their own gym and none of the other gym', async () => {
    for (const uid of [U.admin1, U.manager1, U.coach1]) {
      expect(await ids(uid, `select user_id as id from payments`)).toEqual([U.m1, U.m2].sort());
    }
    expect(await ids(U.admin2, `select user_id as id from payments`)).toEqual([U.member2]);
  });

  it('waitlist rows are visible to the member who owns them and to gym staff only', async () => {
    expect(await ids(U.m3, `select user_id as id from class_waitlist`)).toEqual([U.m3]);
    expect(await ids(U.m1, `select user_id as id from class_waitlist`)).toEqual([]);
    expect(await ids(U.coach1, `select user_id as id from class_waitlist`)).toEqual([U.m3]);
    expect(await ids(U.admin2, `select user_id as id from class_waitlist`)).toEqual([]);
  });

  it('an authenticated user sees only their own tenant row', async () => {
    expect(await ids(U.m1, `select id from tenants`)).toEqual([T1]);
    expect(await ids(U.admin2, `select id from tenants`)).toEqual([T2]);
  });

  it('anon can read tenants (intended: the app lists gyms by slug) but nothing personal', async () => {
    expect(await ids(null, `select id from tenants`)).toEqual([T1, T2].sort());
    for (const t of ['profiles', 'bookings', 'payments', 'classes', 'class_waitlist']) {
      await expect(as(db, null, () => db.query(`select 1 from ${t}`))).resolves.toMatchObject({ rows: [] });
    }
  });

  it('staff cannot update another gym\'s class, payment or profile (0 rows touched)', async () => {
    const klass = await as(db, U.admin1, () => db.query(`update classes set max_capacity = 99 where id = $1`, [c2]));
    expect(klass.affectedRows).toBe(0);
    const pay = await as(db, U.admin1, () => db.query(`update payments set status = 'rejected' where tenant_id = $1`, [T2]));
    expect(pay.affectedRows).toBe(0);
    const prof = await as(db, U.admin1, () => db.query(`update profiles set admin_note = 'x' where id = $1`, [U.member2]));
    expect(prof.affectedRows).toBe(0);
  });

  it('staff cannot insert a class for another gym', async () => {
    await expect(
      as(db, U.admin1, () => db.query(`insert into classes (start_time, end_time, tenant_id) values (now() + interval '1 day', now() + interval '1 day 1 hour', $1)`, [T2])),
    ).rejects.toThrow(/row-level security/);
  });

  it('staff cannot delete another gym\'s booking', async () => {
    const r = await as(db, U.admin1, () => db.query(`delete from bookings where class_id = $1`, [c2]));
    expect(r.affectedRows).toBe(0);
  });

  it('a member cannot update another member\'s profile in the same gym', async () => {
    await expect(as(db, U.m1, () => db.query(`update profiles set full_name = 'hacked' where id = $1`, [U.m2]))).resolves.toMatchObject({ affectedRows: 0 });
  });

  it('a member cannot change their own role, gym, plan or solvency (the guard trigger resets them)', async () => {
    await as(db, U.m1, () => db.query(`update profiles set role = 'admin', tenant_id = $2, is_solvent = false, plan = null, admin_note = 'x', full_name = 'Renamed' where id = $1`, [U.m1, T2]));
    const p = (await db.query<Record<string, unknown>>(`select role, tenant_id, is_solvent, plan is not null as has_plan, admin_note, full_name from profiles where id = $1`, [U.m1])).rows[0];
    expect(p).toMatchObject({ role: 'member', tenant_id: T1, is_solvent: true, has_plan: true, admin_note: null, full_name: 'Renamed' });
  });

  it('a member cannot create a payment on behalf of someone else', async () => {
    await expect(
      as(db, U.m1, () => db.query(`insert into payments (user_id, tenant_id, amount) values ($1,$2,10)`, [U.m2, T1])),
    ).rejects.toThrow(/row-level security/);
  });

  it('a member cannot create a payment in another gym', async () => {
    await expect(
      as(db, U.m1, () => db.query(`insert into payments (user_id, tenant_id, amount) values ($1,$2,10)`, [U.m1, T2])),
    ).rejects.toThrow(/row-level security/);
  });

  it('a member cannot delete payments or other members\' bookings', async () => {
    expect((await as(db, U.m1, () => db.query(`delete from payments`))).affectedRows).toBe(0);
    expect((await as(db, U.m2, () => db.query(`delete from bookings where user_id = $1`, [U.m1]))).affectedRows).toBe(0);
  });

  it('a member cannot edit classes or tenants', async () => {
    expect((await as(db, U.m1, () => db.query(`update classes set max_capacity = 1`))).affectedRows).toBe(0);
    expect((await as(db, U.m1, () => db.query(`update tenants set name = 'x'`))).affectedRows).toBe(0);
  });

  it('only gym admins/managers (not coaches) can delete profiles and payments', async () => {
    expect((await as(db, U.coach1, () => db.query(`delete from payments`))).affectedRows).toBe(0);
    expect((await as(db, U.admin1, () => db.query(`delete from payments`))).affectedRows).toBe(2);
    expect((await db.query<{ n: number }>(`select count(*)::int n from payments where tenant_id = $1`, [T2])).rows[0].n).toBe(1);
  });
});
