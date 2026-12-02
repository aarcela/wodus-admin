// KNOWN ISSUES: the security findings from the 2026-12-01 audit (PR #31, supabase/migrations/README-security-hardening.md
// and supabase/proposals/20261201120500_security_hardening_guards_PROPOSED.sql).
//
// Each test below pins what production does TODAY (snapshot 2026-11-30), so CI stays green while the holes are open
// and each hole is proven reproducible (not just claimed). Every test says "WHEN PR #31 IS APPLIED" what flips.
// When the guards are applied to production and the snapshot is refreshed, these tests will FAIL on purpose:
// invert the assertion (the "secure" line is in the comment next to each) and move the test to rls-tenant-isolation.test.ts.
//
// Nothing here applies PR #31 anywhere. These tests only read the snapshot of what production has now.
import { beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { type ProdDb, loadProdDb, seedTwoGyms, createClass, as, T1, T2, U } from './helpers/prod-db';

let db: ProdDb;
type Row = Record<string, unknown>;
const profile = async (id: string) => (await db.query<Row>(`select role, tenant_id from profiles where id = $1`, [id])).rows[0];

describe('KNOWN ISSUE #1 - staff can rewrite their own role and gym (PR #31 block A)', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => { await seedTwoGyms(db); });

  it('a coach can make themselves admin', async () => {
    await as(db, U.coach1, () => db.query(`update profiles set role = 'admin' where id = $1`, [U.coach1]));
    // After PR #31: role stays 'coach'.
    expect((await profile(U.coach1)).role).toBe('admin');
  });

  it('a coach can move themselves into another gym (tenant ids are readable by anon)', async () => {
    await as(db, U.coach1, () => db.query(`update profiles set tenant_id = $1 where id = $2`, [T2, U.coach1]));
    // After PR #31: tenant_id stays T1.
    expect((await profile(U.coach1)).tenant_id).toBe(T2);
  });

  it('once in the other gym the coach reads that gym\'s members', async () => {
    await as(db, U.coach1, () => db.query(`update profiles set role = 'admin', tenant_id = $1 where id = $2`, [T2, U.coach1]));
    const seen = await as(db, U.coach1, async () => (await db.query<{ id: string }>(`select id from profiles`)).rows.map((r) => r.id));
    expect(seen).toContain(U.member2); // After PR #31: not reachable.
  });

  it('a manager can also promote themselves to admin', async () => {
    await as(db, U.manager1, () => db.query(`update profiles set role = 'admin' where id = $1`, [U.manager1]));
    expect((await profile(U.manager1)).role).toBe('admin'); // After PR #31: stays 'manager'.
  });

  it('control: a MEMBER cannot do the same (the guard trigger resets the columns)', async () => {
    await as(db, U.m1, () => db.query(`update profiles set role = 'admin', tenant_id = $1 where id = $2`, [T2, U.m1]));
    expect(await profile(U.m1)).toMatchObject({ role: 'member', tenant_id: T1 });
  });
});

describe('KNOWN ISSUE #2 - any member can read other members\' medical and personal fields (PR #31 audit item 2, no SQL yet)', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => {
    await seedTwoGyms(db);
    await db.query(
      `update profiles set has_medical_condition = true, medical_condition_text = 'MEDICAL-SENTINEL', allergies_text = 'ALLERGY-SENTINEL',
              injury_text = 'INJURY-SENTINEL', emergency_contact_phone = '000', birth_date = '1990-01-01', phone = '111', admin_note = 'NOTE-SENTINEL' where id = $1`,
      [U.m2],
    );
  });

  it('member 1 can select member 2\'s medical condition, allergies, injury, emergency contact, phone and admin note', async () => {
    const r = await as(db, U.m1, () => db.query<Row>(
      `select medical_condition_text, allergies_text, injury_text, emergency_contact_phone, phone, birth_date::text bd, admin_note from profiles where id = $1`, [U.m2]));
    // After the fix (members read a narrow view): zero rows from profiles for other members, or nulls.
    expect(r.rows).toHaveLength(1);
    expect(r.rows[0]).toMatchObject({
      medical_condition_text: 'MEDICAL-SENTINEL', allergies_text: 'ALLERGY-SENTINEL', injury_text: 'INJURY-SENTINEL',
      emergency_contact_phone: '000', phone: '111', bd: '1990-01-01', admin_note: 'NOTE-SENTINEL',
    });
  });

  it('control: a member of ANOTHER gym cannot read them', async () => {
    const r = await as(db, U.member2, () => db.query<Row>(`select medical_condition_text from profiles where id = $1`, [U.m2]));
    expect(r.rows).toHaveLength(0);
  });
});

describe('KNOWN ISSUE #3 - sign-up trusts user-supplied tenant_id (PR #31 migration section 5)', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => { await seedTwoGyms(db); });

  const signup = async (id: string, userMeta: object, appMeta: object) => {
    await db.query(`insert into auth.users (id, email, raw_user_meta_data, raw_app_meta_data) values ($1,$2,$3,$4)`, [id, `${id}@example.test`, JSON.stringify(userMeta), JSON.stringify(appMeta)]);
    return (await db.query<Row>(`select tenant_id, role from profiles where id = $1`, [id])).rows[0];
  };

  it('handle_new_user joins the gym named in raw_user_meta_data (client-controlled) when app_metadata has none', async () => {
    const p = await signup('00000000-0000-4000-8000-0000000000aa', { full_name: 'Stranger', tenant_id: T2 }, {});
    // After PR #31: tenant_id is null (only app_metadata, set by the server, counts).
    expect(p).toEqual({ tenant_id: T2, role: 'member' });
  });

  it('control: the server path (app_metadata.tenant_id) joins the right gym as a member', async () => {
    expect(await signup('00000000-0000-4000-8000-0000000000ab', { full_name: 'Joiner' }, { tenant_id: T1 })).toEqual({ tenant_id: T1, role: 'member' });
  });

  it('control: app_metadata wins over a conflicting raw_user_meta_data', async () => {
    expect(await signup('00000000-0000-4000-8000-0000000000ac', { tenant_id: T2 }, { tenant_id: T1 })).toEqual({ tenant_id: T1, role: 'member' });
  });
});

describe('KNOWN ISSUE #4 - a member can insert an already-approved payment (PR #31 block B)', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => { await seedTwoGyms(db); });

  it('insert with status approved succeeds', async () => {
    await as(db, U.m1, () => db.query(`insert into payments (user_id, tenant_id, amount, status) values ($1,$2,999,'approved')`, [U.m1, T1]));
    const n = (await db.query<{ n: number }>(`select count(*)::int n from payments where status = 'approved' and user_id = $1`, [U.m1])).rows[0].n;
    expect(n).toBe(1); // After PR #31: the insert is rejected by RLS, n = 0.
  });

  it('an inserted approved payment shows up as paid revenue in the gym\'s payments list', async () => {
    await as(db, U.m1, () => db.query(`insert into payments (user_id, tenant_id, amount, status) values ($1,$2,999,'approved')`, [U.m1, T1]));
    const seen = await as(db, U.admin1, async () => (await db.query<Row>(`select amount::int a from payments where status = 'approved'`)).rows);
    expect(seen).toEqual([{ a: 999 }]);
  });

  it('control: a pending proof is fine, and approve_payment (admin) is the only path that activates a member', async () => {
    await as(db, U.m1, () => db.query(`insert into payments (user_id, tenant_id, amount, status) values ($1,$2,50,'pending')`, [U.m1, T1]));
    expect((await db.query<{ n: number }>(`select count(*)::int n from payments where status = 'pending'`)).rows[0].n).toBe(1);
  });
});

describe('KNOWN ISSUE #5 - coaches can approve or edit payments through the API (PR #31 block B)', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => { await seedTwoGyms(db); });

  it('a coach can set a payment to approved with a plain UPDATE (the UI hides this, the database allows it)', async () => {
    const pid = (await db.query<{ id: string }>(`insert into payments (user_id, tenant_id, amount) values ($1,$2,50) returning id`, [U.m1, T1])).rows[0].id;
    await as(db, U.coach1, () => db.query(`update payments set status = 'approved', amount = 1 where id = $1`, [pid]));
    const row = (await db.query<Row>(`select status, amount::int a from payments where id = $1`, [pid])).rows[0];
    expect(row).toEqual({ status: 'approved', a: 1 }); // After PR #31: unchanged (pending, 50).
  });

  it('control: the approve_payment RPC itself refuses coaches', async () => {
    const pid = (await db.query<{ id: string }>(`insert into payments (user_id, tenant_id, amount) values ($1,$2,50) returning id`, [U.m1, T1])).rows[0].id;
    await expect(as(db, U.coach1, () => db.query(`select public.approve_payment($1)`, [pid]))).rejects.toThrow();
  });
});

describe('KNOWN ISSUE #6 - gym admins can edit their own gym\'s billing columns (PR #31 block C)', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => { await seedTwoGyms(db); });

  it('an admin can change platform_plan, extend the trial, set the AI limit and reactivate the gym', async () => {
    await db.query(`update tenants set platform_plan = 'trial', trial_ends_at = now() + interval '5 days', is_active = false, ai_monthly_question_limit = 10 where id = $1`, [T1]);
    await as(db, U.admin1, () => db.query(`update tenants set platform_plan = 'pro', trial_ends_at = now() + interval '3650 days', is_active = true, ai_monthly_question_limit = 10000 where id = $1`, [T1]));
    const t = (await db.query<Row>(`select platform_plan, is_active, ai_monthly_question_limit, trial_ends_at > now() + interval '3000 days' as long_trial from tenants where id = $1`, [T1])).rows[0];
    expect(t).toEqual({ platform_plan: 'pro', is_active: true, ai_monthly_question_limit: 10000, long_trial: true }); // After PR #31: unchanged.
  });

  it('a manager can do it too, but a coach and a member cannot', async () => {
    await as(db, U.manager1, () => db.query(`update tenants set platform_plan = 'pro' where id = $1`, [T1]));
    expect((await db.query<Row>(`select platform_plan from tenants where id = $1`, [T1])).rows[0]).toEqual({ platform_plan: 'pro' });
    await db.query(`update tenants set platform_plan = 'growth' where id = $1`, [T1]);
    for (const uid of [U.coach1, U.m1]) {
      expect((await as(db, uid, () => db.query(`update tenants set platform_plan = 'pro' where id = $1`, [T1]))).affectedRows).toBe(0);
    }
  });

  it('control: an admin cannot edit ANOTHER gym\'s tenant row', async () => {
    expect((await as(db, U.admin1, () => db.query(`update tenants set platform_plan = 'pro' where id = $1`, [T2]))).affectedRows).toBe(0);
  });
});

describe('KNOWN ISSUE #7 - members can write their own bookings directly, skipping book_class (PR #31 block D)', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => { await seedTwoGyms(db); });

  it('a member can insert a booking into a FULL class (capacity is not enforced by the table)', async () => {
    const c = await createClass(db, 1);
    await as(db, U.m1, () => db.query(`select public.book_class($1)`, [c]));
    await as(db, U.m2, () => db.query(`insert into bookings (user_id, class_id, tenant_id) values ($1,$2,$3)`, [U.m2, c, T1]));
    const n = (await db.query<{ n: number }>(`select count(*)::int n from bookings where class_id = $1`, [c])).rows[0].n;
    expect(n).toBe(2); // 2 bookings in a 1-seat class. After PR #31: the insert is refused, n = 1.
  });

  it('a member can book while overdue (payment block is skipped)', async () => {
    const c = await createClass(db, 5);
    await db.query(`update profiles set plan = null where id = $1`, [U.m1]);
    await as(db, U.m1, () => db.query(`insert into bookings (user_id, class_id, tenant_id) values ($1,$2,$3)`, [U.m1, c, T1]));
    expect((await db.query<{ n: number }>(`select count(*)::int n from bookings where class_id = $1`, [c])).rows[0].n).toBe(1);
  });

  it('a member can mark themselves "attended" (feeds streaks and milestones)', async () => {
    const c = await createClass(db, 5);
    await as(db, U.m1, () => db.query(`select public.book_class($1)`, [c]));
    await as(db, U.m1, () => db.query(`update bookings set status = 'attended' where user_id = $1 and class_id = $2`, [U.m1, c]));
    expect((await db.query<Row>(`select status from bookings where user_id = $1`, [U.m1])).rows[0]).toEqual({ status: 'attended' });
  });

  it('a member can delete their booking directly inside the cancel window (cancel_booking would refuse)', async () => {
    const c = await createClass(db, 5, T1, 30);
    await as(db, U.m1, () => db.query(`select public.book_class($1)`, [c]));
    await db.query(`update classes set start_time = now() + interval '10 minutes', end_time = now() + interval '70 minutes' where id = $1`, [c]);
    expect((await as(db, U.m1, async () => (await db.query<{ r: Row }>(`select public.cancel_booking($1) r`, [c])).rows[0].r))).toMatchObject({ status: 'error' });
    const del = await as(db, U.m1, () => db.query(`delete from bookings where user_id = $1 and class_id = $2`, [U.m1, c]));
    expect(del.affectedRows).toBe(1); // After PR #31: 0.
  });

  it('a member can book into ANOTHER gym\'s class by stamping their own tenant_id on the row', async () => {
    const other = await createClass(db, 5, T2);
    await as(db, U.m1, () => db.query(`insert into bookings (user_id, class_id, tenant_id) values ($1,$2,$3)`, [U.m1, other, T1]));
    expect((await db.query<{ n: number }>(`select count(*)::int n from bookings where class_id = $1`, [other])).rows[0].n).toBe(1);
    // It takes a seat in the other gym's class.
    expect((await db.query<{ n: number }>(`select public.class_active_occupancy($1) n`, [other])).rows[0].n).toBe(1);
    // After PR #31 (bookings_guard_class_tenant): the insert raises.
  });

  it('control: a member cannot insert a booking for someone else', async () => {
    const c = await createClass(db, 5);
    await expect(as(db, U.m1, () => db.query(`insert into bookings (user_id, class_id, tenant_id) values ($1,$2,$3)`, [U.m2, c, T1]))).rejects.toThrow(/row-level security/);
  });
});

describe('KNOWN ISSUE F - a logged-in user can insert their own profile row with any role (PR #31 block F)', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => { await seedTwoGyms(db); });

  it('with no profile row yet, a user can create one as admin of any gym', async () => {
    const uid = '00000000-0000-4000-8000-0000000000ad';
    await db.query(`insert into auth.users (id, email) values ($1,'x@example.test')`, [uid]);
    await db.query(`delete from profiles where id = $1`, [uid]); // normally handle_new_user has already created the row
    await as(db, uid, () => db.query(`insert into profiles (id, role, tenant_id) values ($1,'admin',$2)`, [uid, T2]));
    expect(await profile(uid)).toEqual({ role: 'admin', tenant_id: T2 }); // After PR #31: policy dropped, insert refused.
  });
});

describe('Anonymous callers (audit section 1): limited, by design today', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => { await seedTwoGyms(db); });

  it('anon can read the seat count of any class UUID via class_active_occupancy (low severity; PR #31 revokes anon)', async () => {
    const c = await createClass(db, 5);
    const r = await as(db, null, () => db.query<{ n: number }>(`select public.class_active_occupancy($1) n`, [c]));
    expect(r.rows[0].n).toBe(0);
  });

  it('anon HAS execute rights on the login-only RPCs today (PR #31 revokes them), but their own guards refuse the call', async () => {
    const c = await createClass(db, 5);
    for (const fn of ['public.coach_get_roster(uuid)', 'public.class_active_occupancy(uuid)']) {
      const r = await db.query<{ ok: boolean }>(`select has_function_privilege('anon', $1, 'execute') ok`, [fn]);
      expect(r.rows[0].ok, fn).toBe(true); // After PR #31: false.
    }
    await expect(as(db, null, () => db.query(`select * from public.coach_get_roster($1)`, [c]))).rejects.toThrow(/Not authorized for this class/);
    // Control: book_class is not executable by anon at all.
    expect((await db.query<{ ok: boolean }>(`select has_function_privilege('anon', 'public.book_class(uuid)', 'execute') ok`)).rows[0].ok).toBe(false);
  });
});
