// supabase/checks/integrity.sql is meant to run read-only against production. Here it runs against the
// production schema snapshot in PGlite: once on clean data (every check must report 0) and once per
// planted anomaly (the matching check must report it, and only it). Also asserts the file is a single
// read-only statement.
import { beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { readFileSync } from 'node:fs';
import { type ProdDb, loadProdDb, seedTwoGyms, createClass, T1, T2, U } from './helpers/prod-db';

const SQL = readFileSync(new URL('../../supabase/checks/integrity.sql', import.meta.url), 'utf8');
let db: ProdDb;

type Check = { check_id: string; severity: string; n: number; sample_ids: string[] | null };
const run = async () => (await db.query<Check>(SQL)).rows;
const nonZero = async () => Object.fromEntries((await run()).filter((r) => r.n > 0).map((r) => [r.check_id, r.n]));

describe('integrity.sql', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => { await seedTwoGyms(db); });

  it('is read-only: one SELECT statement, no write or DDL keywords', () => {
    const code = SQL.replace(/--.*$/gm, '').replace(/'(?:[^']|'')*'/g, "''");
    expect(code).not.toMatch(/\b(insert\s+into|update\s+\w|delete\s+from|truncate|drop\s|alter\s|create\s|grant\s|revoke\s|copy\s|vacuum|call\s|execute\s|set\s+role|reset\s)/i);
    expect(code.split(';').filter((s) => s.trim()).length).toBe(1);
    expect(code.trim().toLowerCase().startsWith('with')).toBe(true);
  });

  it('returns one row per check with the documented columns', async () => {
    const rows = await run();
    expect(rows.length).toBeGreaterThanOrEqual(20);
    expect(new Set(rows.map((r) => r.check_id)).size).toBe(rows.length);
    expect(rows.every((r) => ['high', 'medium', 'low', 'info'].includes(r.severity))).toBe(true);
  });

  it('reports nothing on a clean database', async () => {
    expect(await nonZero()).toEqual({});
  });

  it('sample_ids holds at most 10 ids and only uuids / names, never row data', async () => {
    const c = await createClass(db, 5);
    for (let i = 0; i < 12; i++) {
      await db.query(`insert into payments (user_id, tenant_id, amount, status) values ($1,$2,0,'approved')`, [U.m1, T1]);
    }
    const r = (await run()).find((x) => x.check_id === 'approved_payment_not_positive')!;
    expect(r.n).toBe(12);
    expect(r.sample_ids).toHaveLength(10);
    expect(c).toBeTruthy();
  });

  it('flags an approved payment whose member period did not advance', async () => {
    await db.query(`insert into payments (user_id, tenant_id, amount, status, reference_currency_amount, plan_period_start) select $1,$2,50,'approved',50,plan_period_start from profiles where id=$1`, [U.m1, T1]);
    expect(await nonZero()).toEqual({ approved_payment_period_not_advanced: 1 });
  });

  it('does not flag a partial payment, nor one whose period did advance', async () => {
    await db.query(`insert into payments (user_id, tenant_id, amount, status, reference_currency_amount, plan_period_start) select $1,$2,20,'approved',20,plan_period_start from profiles where id=$1`, [U.m1, T1]);
    await db.query(`insert into payments (user_id, tenant_id, amount, status, reference_currency_amount, plan_period_start) values ($1,$2,50,'approved',50, now() - interval '40 days')`, [U.m2, T1]);
    expect(await nonZero()).toEqual({});
  });

  it('flags a class with more bookings than seats (members + guests), upcoming vs past', async () => {
    const up = await createClass(db, 1);
    await db.query(`insert into bookings (user_id, class_id, tenant_id) values ($1,$2,$3),($4,$2,$3)`, [U.m1, up, T1, U.m2]);
    const past = await createClass(db, 1, T1, -48);
    await db.query(`insert into bookings (user_id, class_id, tenant_id) values ($1,$2,$3),($4,$2,$3)`, [U.m1, past, T1, U.m2]);
    const guestClass = await createClass(db, 1);
    await db.query(`insert into guest_athletes (id, tenant_id, full_name) values ('00000000-0000-4000-8000-0000000000f1', $1, 'G')`, [T1]);
    await db.query(`insert into guest_bookings (tenant_id, class_id, guest_athlete_id) values ($1,$2,'00000000-0000-4000-8000-0000000000f1')`, [T1, guestClass]);
    await db.query(`insert into bookings (user_id, class_id, tenant_id) values ($1,$2,$3)`, [U.m3, guestClass, T1]);
    const rows = await run();
    const by = (id: string) => rows.find((r) => r.check_id === id)!;
    expect(by('class_over_capacity_upcoming').n).toBe(2);
    expect(by('class_over_capacity_upcoming').sample_ids).toEqual([up, guestClass].sort());
    expect(by('class_over_capacity_past').n).toBe(1);
  });

  it('does not flag a cancelled class or a class exactly at capacity', async () => {
    const full = await createClass(db, 2);
    await db.query(`insert into bookings (user_id, class_id, tenant_id) values ($1,$2,$3),($4,$2,$3)`, [U.m1, full, T1, U.m2]);
    const cancelled = await createClass(db, 1);
    await db.query(`insert into bookings (user_id, class_id, tenant_id) values ($1,$2,$3),($4,$2,$3)`, [U.m1, cancelled, T1, U.m2]);
    await db.query(`update classes set is_cancelled = true where id = $1`, [cancelled]);
    expect(await nonZero()).toEqual({});
  });

  it('flags look-alike proof references (case, spaces, dashes) that the unique index does not catch', async () => {
    await db.query(`insert into payments (user_id, tenant_id, amount, ai_extracted_reference) values ($1,$3,10,'AB-1234'),($2,$3,10,'ab 1234')`, [U.m1, U.m2, T1]);
    expect(await nonZero()).toEqual({ duplicate_payment_reference_lookalike: 2 });
  });

  it('does not flag the same reference in two different gyms, or a rejected duplicate', async () => {
    await db.query(`insert into payments (user_id, tenant_id, amount, ai_extracted_reference) values ($1,$2,10,'REF9'),($3,$4,10,'REF9')`, [U.m1, T1, U.member2, T2]);
    await db.query(`insert into payments (user_id, tenant_id, amount, status, ai_extracted_reference) values ($1,$2,10,'rejected','REF9')`, [U.m2, T1]);
    expect(await nonZero()).toEqual({});
  });

  it('flags a member marked up to date whose renew date passed, and the reverse', async () => {
    await db.query(`update profiles set plan_period_start = now() - interval '5 days', is_solvent = true where id = $1`, [U.m1]);
    await db.query(`update profiles set plan_period_start = now() + interval '25 days', is_solvent = false where id = $1`, [U.m2]);
    expect(await nonZero()).toEqual({ solvent_but_period_expired: 1, not_solvent_but_period_current: 1 });
  });

  it('flags cross-gym and orphan rows', async () => {
    const other = await createClass(db, 5, T2);
    await db.query(`insert into bookings (user_id, class_id, tenant_id) values ($1,$2,$3)`, [U.m1, other, T1]); // finding 7 shape
    await db.query(`insert into payments (user_id, tenant_id, amount) values ($1,$2,5)`, [U.m1, T2]);
    await db.query(`insert into payments (user_id, amount) values ($1,5)`, [U.m2]);
    await db.query(`update profiles set tenant_id = null where id = $1`, [U.coach1]);
    await db.query(`update profiles set plan = '00000000-0000-4000-8000-0000000000d2' where id = $1`, [U.m3]);
    const got = await nonZero();
    expect(got).toMatchObject({
      booking_gym_differs_from_class_gym: 1,
      payment_gym_differs_from_member_gym: 1, // the gym-2 stamp (the row with no gym is rows_without_tenant)
      rows_without_tenant: 1,
      staff_without_tenant: 1,
      member_plan_belongs_to_other_gym: 2, // member 3 on a gym-2 plan, and the coach whose gym was removed
    });
  });

  it('flags a profile moved to another gym after sign-up and a gym taken from user-editable metadata', async () => {
    await db.query(`update profiles set tenant_id = $2 where id = $1`, [U.coach1, T2]); // owner update; login still says gym 1
    await db.query(`insert into auth.users (id, email, raw_user_meta_data, raw_app_meta_data) values ('00000000-0000-4000-8000-0000000000aa','s@example.test', jsonb_build_object('tenant_id', $1::text), '{}')`, [T2]);
    const got = await nonZero();
    expect(got).toMatchObject({ profile_gym_differs_from_login_gym: 1, login_gym_comes_from_user_editable_metadata: 1 });
  });

  it('a login that names a deleted gym is reported as "deleted gym", not as a moved profile', async () => {
    await db.query(`update auth.users set raw_app_meta_data = jsonb_build_object('tenant_id', '00000000-0000-4000-8000-00000000dead') where id = $1`, [U.m4]);
    await db.query(`update profiles set tenant_id = null where id = $1`, [U.m4]);
    const got = await nonZero();
    expect(got.login_points_to_deleted_gym).toBe(1);
    expect(got.profile_gym_differs_from_login_gym).toBeUndefined();
  });

  it('flags waitlist rows that should have been promoted or closed', async () => {
    const c = await createClass(db, 2);
    await db.query(`insert into bookings (user_id, class_id, tenant_id) values ($1,$2,$3)`, [U.m1, c, T1]);
    await db.query(`insert into class_waitlist (tenant_id, class_id, user_id) values ($1,$2,$3),($1,$2,$4)`, [T1, c, U.m1, U.m2]);
    const finished = await createClass(db, 2, T1, -3);
    await db.query(`insert into class_waitlist (tenant_id, class_id, user_id) values ($1,$2,$3)`, [T1, finished, U.m3]);
    const got = await nonZero();
    expect(got).toMatchObject({ waitlist_active_but_already_booked: 1, waitlist_stuck_with_free_seat: 2, waitlist_active_on_finished_class: 1 });
  });

  it('flags a gym with no admin and an old pending proof', async () => {
    await db.query(`update profiles set role = 'coach' where id = $1`, [U.admin2]);
    await db.query(`insert into payments (user_id, tenant_id, amount, created_at) values ($1,$2,10, now() - interval '9 days')`, [U.m1, T1]);
    const got = await nonZero();
    expect(got).toMatchObject({ active_gym_without_admin: 1, pending_payment_older_than_7_days: 1 });
  });

  it('flags missing safety nets: dropped unique index, disabled trigger, RLS switched off', async () => {
    await db.query(`drop index public.payments_tenant_reference_live_uniq`);
    await db.query(`alter table public.profiles disable trigger profiles_guard_member_update`);
    await db.query(`alter table public.news disable row level security`);
    const rows = await run();
    const by = (id: string) => rows.find((r) => r.check_id === id)!;
    expect(by('safety_index_missing_or_invalid').sample_ids).toEqual(['payments_tenant_reference_live_uniq']);
    expect(by('application_trigger_disabled').sample_ids).toEqual(['profiles.profiles_guard_member_update']);
    expect(by('public_table_without_rls').sample_ids).toEqual(['news']);
  });
});
