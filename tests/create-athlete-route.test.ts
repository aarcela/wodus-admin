// POST /api/admin/users creates athletes as paid (is_solvent = true). A paid athlete needs a renew
// date whatever the plan type; before this fix only pack plans got one, so monthly/weekly/unlimited
// athletes stayed solvent with plan_period_start = null (55 rows at Guerreros and Test by Dec 2026).
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { buildNewMemberPlanFields } from '@/lib/plan-period';
import { nextMonthlyRenewDate, renewDateToIso } from '@/lib/renew-date';
import { fakeSupabase } from './fake-supabase';

const TENANT = '11111111-1111-4111-8111-111111111111';
const MONTHLY = '22222222-2222-4222-8222-222222222221';
const WEEKLY = '22222222-2222-4222-8222-222222222222';
const PACK = '22222222-2222-4222-8222-222222222223';

type Rows = Record<string, Record<string, unknown>[]>;
let tables: Rows;
let client: ReturnType<typeof fakeSupabase>;
let callerRole = 'admin';

vi.mock('@/lib/require-staff-api', () => ({
  requireStaffApi: async () => ({
    user: { id: 'staff-1', email_confirmed_at: '2026-01-01T00:00:00Z' },
    profile: { role: callerRole, tenant_id: TENANT },
  }),
}));
vi.mock('@/lib/supabase-admin', () => ({
  get supabaseAdmin() {
    return Object.assign(client, {
      auth: {
        admin: {
          generateLink: async () => ({
            data: { user: { id: 'new-user' }, properties: { hashed_token: 'x', action_link: 'https://x.test/a?token=x' } },
            error: null,
          }),
          updateUserById: async () => ({ error: null }),
          createUser: async () => ({ data: { user: { id: 'new-user' } }, error: null }),
        },
      },
    });
  },
}));
vi.mock('@/lib/member-invite-link', () => ({ buildMemberInviteEmailLink: () => 'https://x.test/invite' }));
vi.mock('@/lib/email/memberInviteEmail', () => ({ sendMemberInviteEmail: async () => undefined }));
vi.mock('@/lib/email/tenant-name', () => ({ getTenantDisplayName: async () => 'Gym' }));
vi.mock('@/lib/whatsapp', () => ({ sendWelcomeWhatsApp: async () => undefined }));
vi.mock('@/lib/sync-auth-phone', () => ({ findUserIdByPhone: async () => null, syncAuthPhone: async () => undefined }));

function seed(tz = 'America/Caracas') {
  tables = {
    tenants: [{ id: TENANT, settings: { timezone: tz } }],
    membership_plans: [
      { id: MONTHLY, tenant_id: TENANT, is_active: true, price_usd: 80, limit_type: 'none', weekly_limit: null, created_at: '2026-01-01' },
      { id: WEEKLY, tenant_id: TENANT, is_active: true, price_usd: 30, limit_type: 'weekly', weekly_limit: 3, created_at: '2026-01-02' },
      { id: PACK, tenant_id: TENANT, is_active: true, price_usd: 40, limit_type: 'period', weekly_limit: null, validity_days: 30, created_at: '2026-01-03' },
    ],
    // The auth trigger has already created the profile when the route updates it.
    profiles: [{ id: 'new-user', tenant_id: TENANT, role: 'member', plan: null, plan_period_start: null, is_solvent: false }],
  };
  client = fakeSupabase(tables);
}

async function create(body: Record<string, unknown>) {
  const { POST } = await import('@/app/api/admin/users/route');
  const res = await POST(
    new Request('http://x.test/api/admin/users', {
      method: 'POST',
      body: JSON.stringify({ email: 'a@b.test', full_name: 'New Athlete', password: 'Passw0rd!', ...body }),
    }),
  );
  if (!res) throw new Error('route returned no response');
  return { status: res.status, json: await res.json() };
}

const nextMonth = (tz = 'America/Caracas') => renewDateToIso(nextMonthlyRenewDate(null, tz), tz);

describe('POST /api/admin/users: renew date for a new paid athlete', () => {
  beforeEach(() => {
    callerRole = 'admin';
    seed();
  });

  it('gives a monthly / unlimited plan the same day next month (gym timezone)', async () => {
    const res = await create({ role: 'member', plan: MONTHLY });
    expect(res.status).toBe(200);
    const p = tables.profiles[0];
    expect(p.is_solvent).toBe(true);
    expect(p.plan).toBe(MONTHLY);
    expect(p.plan_period_start).toBe(nextMonth());
    expect(new Date(p.plan_period_start as string).getTime()).toBeGreaterThan(Date.now());
    expect(p.plan_usage_offset ?? 0).toBe(0);
  });

  it('gives a weekly plan a renew date too', async () => {
    await create({ role: 'member', plan: WEEKLY });
    expect(tables.profiles[0].plan_period_start).toBe(nextMonth());
  });

  it('starts a pack (period) plan now, not next month', async () => {
    const before = Date.now();
    await create({ role: 'member', plan: PACK });
    const start = new Date(tables.profiles[0].plan_period_start as string).getTime();
    expect(start).toBeGreaterThanOrEqual(before - 1000);
    expect(start).toBeLessThanOrEqual(Date.now() + 1000);
  });

  it('uses the gym timezone: renew date is local midnight', async () => {
    seed('America/Bogota');
    await create({ role: 'member', plan: MONTHLY });
    expect(tables.profiles[0].plan_period_start).toBe(nextMonth('America/Bogota'));
    expect(tables.profiles[0].plan_period_start as string).toMatch(/T05:00:00\.000Z$/);
  });

  it('leaves staff accounts as before: no renew date on a monthly plan', async () => {
    await create({ role: 'coach', plan: MONTHLY });
    expect(tables.profiles[0].role).toBe('coach');
    expect(tables.profiles[0].plan_period_start).toBeNull();
  });
});

describe('buildNewMemberPlanFields', () => {
  beforeEach(() => seed());

  it('monthly: next-month renew date; pack: now', async () => {
    const monthly = await buildNewMemberPlanFields(client, MONTHLY, TENANT);
    expect(monthly.plan_period_start).toBe(nextMonth());
    const pack = await buildNewMemberPlanFields(client, PACK, TENANT);
    expect(Math.abs(new Date(pack.plan_period_start as string).getTime() - Date.now())).toBeLessThan(2000);
  });

  it('falls back to Caracas when the gym has no timezone', async () => {
    tables.tenants[0].settings = {};
    const f = await buildNewMemberPlanFields(client, MONTHLY, TENANT);
    expect(f.plan_period_start).toBe(nextMonth('America/Caracas'));
  });
});
