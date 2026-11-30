// The approve_payment migration is a SQL port of lib/plan-period.ts + lib/renew-date.ts.
// These tests run the real migration in an in-process Postgres (PGlite) with a minimal
// stand-in schema and compare it, case by case, with the TypeScript implementation it
// replaces. It checks the logic and the guards; it does not check RLS or concurrency.
// (The renew-date comparison uses the real clock for both sides.)
import { beforeAll, describe, expect, it } from 'vitest';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';
import { nextMonthlyRenewDate, renewDateToIso } from '@/lib/renew-date';
import { buildPaymentApprovedProfileUpdate } from '@/lib/plan-period';
import { fakeSupabase } from '../fake-supabase';

const T1 = '00000000-0000-0000-0000-0000000000a1';
const T2 = '00000000-0000-0000-0000-0000000000a2';
const ADMIN = '00000000-0000-0000-0000-0000000000b1';
const COACH = '00000000-0000-0000-0000-0000000000b2';
const OTHER_ADMIN = '00000000-0000-0000-0000-0000000000b3';
const M1 = '00000000-0000-0000-0000-0000000000c1';
const PLAN = '00000000-0000-0000-0000-0000000000d1';

async function createDb() {
  const db = new PGlite();
  await db.exec(`
    create role anon; create role authenticated;
    create schema auth; create schema private;
    create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $$;
    create type plan_limit_type as enum ('none','weekly','period','sessions');
    create type payment_status as enum ('pending','approved','rejected');
    create table tenants(id uuid primary key, settings jsonb default '{}');
    create table profiles(id uuid primary key, role text, tenant_id uuid, plan uuid, plan_period_start timestamptz,
      is_solvent boolean default false, plan_usage_offset int default 5, plan_usage_offset_week_start date default '2026-01-01');
    create table membership_plans(id uuid primary key, tenant_id uuid, price_usd numeric, limit_type plan_limit_type, weekly_limit int);
    create table payments(id uuid primary key default gen_random_uuid(), user_id uuid, tenant_id uuid, status payment_status default 'pending',
      reference_currency_amount numeric, plan_period_start timestamptz);
    create function private.gym_timezone(p_tenant uuid) returns text language sql stable as $$
      select coalesce((select nullif(btrim(t.settings ->> 'timezone'), '') from public.tenants t where t.id = p_tenant),'America/Caracas') $$;
  `);
  const sql = readFileSync(new URL('../../supabase/migrations/20261130180000_approve_payment_rpc.sql', import.meta.url), 'utf8');
  await db.exec(sql);
  return db;
}
let db: PGlite;
async function setup() {
  await db.exec('truncate payments, profiles, membership_plans, tenants; drop trigger if exists t on profiles; drop function if exists boom();');
  await as(db, null);
  return db;
}
type Row = Record<string, unknown>;
const as = (db: PGlite, uid: string | null) =>
  db.exec(`select set_config('request.jwt.claim.sub', '${uid ?? ''}', false)`);

describe('approve_payment migration vs lib/plan-period.ts', () => {
  beforeAll(async () => {
    db = await createDb();
  }, 60000);

  it('next renew date matches nextMonthlyRenewDate + renewDateToIso (7 timezones, ~800 dates)', async () => {
    await setup();
    const tzs = ['America/Caracas','America/New_York','America/Santiago','America/Mexico_City','Europe/Madrid','America/Sao_Paulo','America/Bogota'];
    const now = Date.now();
    const offsetsDays = [-1200,-400,-95,-62,-35,-31,-30,-29,-28,-10,-2,-1,0,1,2,5,29,30,31,45,60,200];
    const times = ['T00:00:00.000Z','T04:00:00.000Z','T03:59:59.000Z','T23:30:00.000Z','T10:15:00.000Z'];
    const iso = (d: number, t: string) => new Date(now + d*86400000).toISOString().slice(0,10) + t;
    const cases: (string|null)[] = [null, '2026-01-31T04:00:00.000Z','2026-03-31T04:00:00.000Z','2026-05-31T04:00:00.000Z','2025-12-31T04:00:00.000Z','2024-02-29T05:00:00.000Z','2026-08-30T04:00:00.000Z'];
    for (const d of offsetsDays) for (const t of times) cases.push(iso(d,t));
    let n = 0;
    for (const tz of tzs) for (const c of cases) {
      const ts = renewDateToIso(nextMonthlyRenewDate(c, tz), tz);
      const r = await db.query<Row>(`select to_char(private.next_monthly_renew_start($1::timestamptz,$2) at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS".000Z"') as v`, [c, tz]);
      expect(r.rows[0].v, `${tz} ${c}`).toBe(ts);
      n++;
    }
    expect(n).toBeGreaterThan(700);
  }, 120000);

  const scenarios: { name: string; price: number|null; limit: string|null; weekly: number|null; plan: boolean; periodStart: string|null; prior: number[]; amt: number; tz?: string }[] = [
    { name: 'full single payment monthly', price: 50, limit: null, weekly: null, plan: true, periodStart: '2026-11-10T04:00:00.000Z', prior: [], amt: 50 },
    { name: 'partial', price: 50, limit: null, weekly: null, plan: true, periodStart: '2026-11-10T04:00:00.000Z', prior: [], amt: 20 },
    { name: 'partial then complete', price: 50, limit: null, weekly: null, plan: true, periodStart: '2026-11-10T04:00:00.000Z', prior: [30], amt: 20 },
    { name: 'overpay', price: 50, limit: null, weekly: null, plan: true, periodStart: '2026-11-10T04:00:00.000Z', prior: [], amt: 80 },
    { name: 'period plan', price: 50, limit: 'period', weekly: null, plan: true, periodStart: '2026-11-10T04:00:00.000Z', prior: [], amt: 50 },
    { name: 'weekly plan', price: 50, limit: null, weekly: 3, plan: true, periodStart: '2026-10-10T04:00:00.000Z', prior: [], amt: 50 },
    { name: 'free plan', price: 0, limit: null, weekly: null, plan: true, periodStart: '2026-11-10T04:00:00.000Z', prior: [], amt: 1 },
    { name: 'no plan', price: null, limit: null, weekly: null, plan: false, periodStart: null, prior: [], amt: 10 },
    { name: 'no plan with period', price: null, limit: null, weekly: null, plan: false, periodStart: '2026-09-15T04:00:00.000Z', prior: [], amt: 10 },
    { name: 'null period start, plan', price: 40, limit: null, weekly: null, plan: true, periodStart: null, prior: [], amt: 40 },
    { name: 'jan31 chain', price: 40, limit: null, weekly: null, plan: true, periodStart: '2026-01-31T04:00:00.000Z', prior: [], amt: 40 },
    { name: 'NY tz', price: 40, limit: null, weekly: null, plan: true, periodStart: '2026-09-30T04:00:00.000Z', prior: [], amt: 40, tz: 'America/New_York' },
  ];

  it.each(scenarios)('same result as buildPaymentApprovedProfileUpdate: $name', async (s) => {
    await setup();
    const tz = s.tz ?? 'America/Caracas';
    await db.query<Row>(`insert into tenants values ($1,$2),($3,'{}')`, [T1, JSON.stringify({ timezone: tz }), T2]);
    await db.query<Row>(`insert into profiles(id,role,tenant_id) values ($1,'admin',$2),($3,'coach',$2),($4,'admin',$5)`, [ADMIN, T1, COACH, OTHER_ADMIN, T2]);
    if (s.plan) await db.query<Row>(`insert into membership_plans values ($1,$2,$3,$4::plan_limit_type,$5)`, [PLAN, T1, s.price, s.limit, s.weekly]);
    await db.query<Row>(`insert into profiles(id,role,tenant_id,plan,plan_period_start) values ($1,'athlete',$2,$3,$4)`, [M1, T1, s.plan ? PLAN : null, s.periodStart]);
    for (const p of s.prior) await db.query<Row>(`insert into payments(user_id,tenant_id,status,reference_currency_amount,plan_period_start) values ($1,$2,'approved',$3,$4)`, [M1, T1, p, s.periodStart]);
    const pay = await db.query<Row>(`insert into payments(user_id,tenant_id,reference_currency_amount,plan_period_start) values ($1,$2,$3,$4) returning id`, [M1, T1, s.amt, s.periodStart]);
    const pid = pay.rows[0].id;

    // TS expectation (payment counted as approved, like the client did)
    const fake = fakeSupabase({
      profiles: [{ id: M1, plan: s.plan ? PLAN : null, tenant_id: T1, plan_period_start: s.periodStart }],
      membership_plans: s.plan ? [{ id: PLAN, tenant_id: T1, price_usd: s.price, limit_type: s.limit, weekly_limit: s.weekly }] : [],
      payments: [...s.prior, s.amt].map((a) => ({ user_id: M1, status: 'approved', plan_period_start: s.periodStart, reference_currency_amount: a })),
      tenants: [{ id: T1, settings: { timezone: tz } }],
    });
    const expected = await buildPaymentApprovedProfileUpdate(fake, M1);

    await as(db, ADMIN);
    const res = (await db.query<Row>(`select public.approve_payment($1) as r`, [pid])).rows[0].r;
    const prof = (await db.query<Row>(`select is_solvent, to_char(plan_period_start at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') ps, plan_usage_offset, plan_usage_offset_week_start from profiles where id=$1`, [M1])).rows[0];
    const status = (await db.query<Row>(`select status from payments where id=$1`, [pid])).rows[0].status;
    expect(status).toBe('approved');
    if (expected === null) {
      expect(res).toEqual({ status: 'approved', activated: false });
      expect(prof.is_solvent).toBe(false);
      expect(prof.plan_usage_offset).toBe(5);
    } else {
      expect(res).toEqual({ status: 'approved', activated: true });
      expect(prof.is_solvent).toBe(true);
      expect(prof.plan_usage_offset).toBe(0);
      expect(prof.plan_usage_offset_week_start).toBeNull();
      if (s.limit === 'period') {
        expect(Math.abs(Date.parse(String(prof.ps)) - Date.parse(expected.plan_period_start!))).toBeLessThan(5000);
      } else {
        expect(prof.ps).toBe(expected.plan_period_start);
      }
    }
  });

  it('guards: login, role, tenant isolation, stale click, rejected payment, rollback on failure', async () => {
    await setup();
    await db.query<Row>(`insert into tenants values ($1,'{}'),($2,'{}')`, [T1, T2]);
    await db.query<Row>(`insert into profiles(id,role,tenant_id) values ($1,'admin',$2),($3,'coach',$2),($4,'admin',$5)`, [ADMIN, T1, COACH, OTHER_ADMIN, T2]);
    await db.query<Row>(`insert into membership_plans values ($1,$2,50,null,null)`, [PLAN, T1]);
    await db.query<Row>(`insert into profiles(id,role,tenant_id,plan,plan_period_start) values ($1,'athlete',$2,$3,'2026-11-10T04:00:00Z')`, [M1, T1, PLAN]);
    const mk = async (status: string) => (await db.query<Row>(`insert into payments(user_id,tenant_id,status,reference_currency_amount,plan_period_start) values ($1,$2,$3::payment_status,50,'2026-11-10T04:00:00Z') returning id`, [M1, T1, status])).rows[0].id;
    const pid = await mk('pending');

    await as(db, null);
    await expect(db.query<Row>(`select public.approve_payment($1)`, [pid])).rejects.toThrow(/Authentication required/);
    await as(db, COACH);
    await expect(db.query<Row>(`select public.approve_payment($1)`, [pid])).rejects.toThrow(/Not authorized/);
    await as(db, OTHER_ADMIN);
    await expect(db.query<Row>(`select public.approve_payment($1)`, [pid])).rejects.toThrow(/Payment not found/);
    expect((await db.query<Row>(`select status from payments where id=$1`, [pid])).rows[0].status).toBe('pending');

    await as(db, ADMIN);
    expect((await db.query<Row>(`select public.approve_payment($1) r`, [pid])).rows[0].r).toEqual({ status: 'approved', activated: true });
    const after1 = (await db.query<Row>(`select plan_period_start from profiles where id=$1`, [M1])).rows[0].plan_period_start;
    // second (stale) click: no second advance
    expect((await db.query<Row>(`select public.approve_payment($1) r`, [pid])).rows[0].r).toEqual({ status: 'already_reviewed' });
    const after2 = (await db.query<Row>(`select plan_period_start from profiles where id=$1`, [M1])).rows[0].plan_period_start;
    expect(after2).toEqual(after1);
    const rej = await mk('rejected');
    expect((await db.query<Row>(`select public.approve_payment($1) r`, [rej])).rows[0].r).toEqual({ status: 'already_reviewed' });

    // rollback: profile update fails -> payment stays pending
    await db.query<Row>(`update profiles set plan_period_start='2026-11-10T04:00:00Z' where id=$1`, [M1]);
    await db.query<Row>(`update payments set status='rejected' where status='approved'`);
    const p2 = await mk('pending');
    await db.exec(`create function boom() returns trigger language plpgsql as $$ begin raise exception 'boom'; end $$;
      create trigger t before update on profiles for each row execute function boom();`);
    await expect(db.query<Row>(`select public.approve_payment($1)`, [p2])).rejects.toThrow(/boom/);
    expect((await db.query<Row>(`select status from payments where id=$1`, [p2])).rows[0].status).toBe('pending');
  });
});
