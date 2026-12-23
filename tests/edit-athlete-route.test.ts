// PUT /api/admin/users/[id]: editing a paid athlete must never leave them without a renew date.
// Before this fix a plan change (monthly plans get no period from buildPlanChangeFields) or a cleared
// date field kept a solvent member at plan_period_start = null, so auto-expiry and reminders skipped them.
// Same rule as creating an athlete (tests/create-athlete-route.test.ts).
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { nextMonthlyRenewDate, renewDateToIso } from '@/lib/renew-date';
import { fakeSupabase } from './fake-supabase';

const TENANT = '11111111-1111-4111-8111-111111111111';
const MONTHLY = '22222222-2222-4222-8222-222222222221';
const MONTHLY_B = '22222222-2222-4222-8222-222222222224';
const PACK = '22222222-2222-4222-8222-222222222223';
const ATHLETE = '33333333-3333-4333-8333-333333333331';
const KEPT = '2027-01-15T04:00:00.000Z';

type Rows = Record<string, Record<string, unknown>[]>;
let tables: Rows;
let client: ReturnType<typeof fakeSupabase>;

vi.mock('@/lib/require-staff-api', () => ({
  requireStaffApi: async () => ({
    user: { id: 'staff-1' },
    profile: { role: 'admin', tenant_id: TENANT },
    get supabase() {
      return client;
    },
  }),
}));
vi.mock('@/lib/supabase-admin', () => ({
  get supabaseAdmin() {
    return Object.assign(client, {
      auth: { admin: { updateUserById: async () => ({ error: null }) } },
    });
  },
}));
vi.mock('@/lib/sync-auth-phone', () => ({ findUserIdByPhone: async () => null, syncAuthPhone: async () => undefined }));

function seed(profile: Record<string, unknown>) {
  tables = {
    tenants: [{ id: TENANT, settings: { timezone: 'America/Caracas' } }],
    membership_plans: [
      { id: MONTHLY, tenant_id: TENANT, is_active: true, limit_type: 'none' },
      { id: MONTHLY_B, tenant_id: TENANT, is_active: true, limit_type: 'none' },
      { id: PACK, tenant_id: TENANT, is_active: true, limit_type: 'period' },
    ],
    profiles: [{ id: ATHLETE, tenant_id: TENANT, role: 'member', plan: MONTHLY, ...profile }],
  };
  client = fakeSupabase(tables);
}

async function save(body: Record<string, unknown>) {
  const { PUT } = await import('@/app/api/admin/users/[id]/route');
  const res = await PUT(
    new Request(`http://x.test/api/admin/users/${ATHLETE}`, {
      method: 'PUT',
      body: JSON.stringify({ email: 'a@b.test', full_name: 'Athlete', role: 'member', ...body }),
    }),
    { params: Promise.resolve({ id: ATHLETE }) },
  );
  if (!res) throw new Error('route returned no response');
  return { status: res.status, profile: tables.profiles[0] };
}

const nextMonth = () => renewDateToIso(nextMonthlyRenewDate(null, 'America/Caracas'), 'America/Caracas');

describe('PUT /api/admin/users/[id]: renew date of a paid athlete', () => {
  beforeEach(() => vi.spyOn(console, 'error').mockImplementation(() => {}));

  it('gives a solvent athlete with no renew date one on any save (next month, gym timezone)', async () => {
    seed({ is_solvent: true, plan_period_start: null });
    const { status, profile } = await save({ plan: MONTHLY });
    expect(status).toBe(200);
    expect(profile.plan_period_start).toBe(nextMonth());
  });

  it('switching to another monthly plan keeps an existing renew date', async () => {
    seed({ is_solvent: true, plan_period_start: KEPT });
    const { profile } = await save({ plan: MONTHLY_B });
    expect(profile.plan).toBe(MONTHLY_B);
    expect(profile.plan_period_start).toBe(KEPT);
  });

  it('switching plans on a solvent athlete with no date gives one', async () => {
    seed({ is_solvent: true, plan_period_start: null });
    const { profile } = await save({ plan: MONTHLY_B });
    expect(profile.plan_period_start).toBe(nextMonth());
  });

  it('clearing the date field of a solvent athlete does not leave it empty', async () => {
    seed({ is_solvent: true, plan_period_start: KEPT });
    const { profile } = await save({ plan: MONTHLY, plan_period_start: '' });
    expect(profile.plan_period_start).toBe(nextMonth());
  });

  it('a date typed by staff is kept as that day in the gym timezone', async () => {
    seed({ is_solvent: true, plan_period_start: null });
    const { profile } = await save({ plan: MONTHLY, plan_period_start: '2027-02-03' });
    expect(profile.plan_period_start).toBe(renewDateToIso('2027-02-03', 'America/Caracas'));
  });

  it('a pack plan starts its period now', async () => {
    seed({ is_solvent: true, plan_period_start: null });
    const before = Date.now();
    const { profile } = await save({ plan: PACK });
    expect(new Date(profile.plan_period_start as string).getTime()).toBeGreaterThanOrEqual(before);
  });

  it('an unpaid athlete with no date stays without one', async () => {
    seed({ is_solvent: false, plan_period_start: null });
    const { profile } = await save({ plan: MONTHLY_B });
    expect(profile.plan_period_start).toBeNull();
  });
});
