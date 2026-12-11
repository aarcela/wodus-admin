// A new paid athlete (POST /api/admin/users) must get a renew date that matches what the database
// itself computes for a member with no period (private.next_monthly_renew_start, used by approve_payment),
// and must not trip the integrity check member_has_plan_but_no_period_start. Covers monthly and pack plans.
import { beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { readFileSync } from 'node:fs';
import { buildNewMemberPlanFields } from '@/lib/plan-period';
import { fakeSupabase } from '../fake-supabase';
import { type ProdDb, loadProdDb, seedTwoGyms, T1, PLAN1, U } from './helpers/prod-db';

const SQL = readFileSync(new URL('../../supabase/checks/integrity.sql', import.meta.url), 'utf8');
const PACK = '00000000-0000-4000-8000-0000000000d3';
let db: ProdDb;

const flagged = async () => {
  const rows = (await db.query<{ check_id: string; n: number }>(SQL)).rows;
  return rows.find((r) => r.check_id === 'member_has_plan_but_no_period_start')!.n;
};

describe('new paid athlete gets a renew date (production schema)', () => {
  beforeAll(async () => { db = await loadProdDb(); }, 120000);
  beforeEach(async () => {
    await seedTwoGyms(db);
    await db.query(
      `insert into public.membership_plans (id, name, price_usd, tenant_id, limit_type, validity_days) values ($1,'Pack 10',40,$2,'period',30)`,
      [PACK, T1],
    );
    await db.query(`update public.tenants set settings = '{"timezone":"America/Caracas"}' where id = $1`, [T1]);
  });

  const appClient = () =>
    fakeSupabase({
      tenants: [{ id: T1, settings: { timezone: 'America/Caracas' } }],
      membership_plans: [
        { id: PLAN1, tenant_id: T1, limit_type: 'none' },
        { id: PACK, tenant_id: T1, limit_type: 'period' },
      ],
    });

  it('old behaviour: a solvent monthly athlete with no period is flagged', async () => {
    await db.query(`update public.profiles set plan_period_start = null where id = $1`, [U.m1]);
    expect(await flagged()).toBe(1);
  });

  it('monthly plan: period equals the database next-renew date and the check stays quiet', async () => {
    const fields = await buildNewMemberPlanFields(appClient(), PLAN1, T1);
    await db.query(`update public.profiles set plan = $2, is_solvent = true, plan_period_start = $3 where id = $1`, [U.m1, PLAN1, fields.plan_period_start]);
    const dbValue = (await db.query<{ d: string }>(`select private.next_monthly_renew_start(null, 'America/Caracas')::timestamptz as d`)).rows[0].d;
    expect(new Date(fields.plan_period_start!).toISOString()).toBe(new Date(dbValue).toISOString());
    expect(await flagged()).toBe(0);
  });

  it('pack plan: period starts now and the check stays quiet', async () => {
    const fields = await buildNewMemberPlanFields(appClient(), PACK, T1);
    await db.query(`update public.profiles set plan = $2, is_solvent = true, plan_period_start = $3 where id = $1`, [U.m2, PACK, fields.plan_period_start]);
    const diff = (await db.query<{ s: number }>(`select abs(extract(epoch from (now() - plan_period_start))) as s from public.profiles where id = $1`, [U.m2])).rows[0].s;
    expect(Number(diff)).toBeLessThan(5);
    expect(await flagged()).toBe(0);
  });
});
