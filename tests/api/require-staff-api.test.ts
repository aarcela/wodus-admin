// The login gate every /api/admin/* route starts with. Supabase auth and the cookie store are replaced by
// stubs (no network); the rules inside requireStaffApi are the real ones: no session -> 401, not admin or
// manager -> 403 (so a coach or a member cannot call staff routes), and the expired-trial write lock.
import { beforeEach, describe, expect, it, vi } from 'vitest';

const state = vi.hoisted(() => ({
  user: null as { id: string } | null,
  profile: null as { role: string; tenant_id: string | null } | null,
  tenant: null as { platform_plan: string; trial_ends_at: string | null } | null,
}));

vi.mock('next/headers', () => ({ cookies: async () => ({ getAll: () => [], set: () => {} }) }));
vi.mock('@supabase/auth-helpers-nextjs', () => ({
  createServerClient: () => ({
    auth: { getUser: async () => ({ data: { user: state.user }, error: state.user ? null : { message: 'no session' } }) },
    from: (table: string) => ({
      select: () => ({
        eq: () => ({
          single: async () => (table === 'profiles' && state.profile ? { data: state.profile, error: null } : { data: null, error: { message: 'none' } }),
          maybeSingle: async () => ({ data: state.tenant, error: null }),
        }),
      }),
    }),
  }),
}));

import { requireStaffApi } from '@/lib/require-staff-api';

type Gate = Awaited<ReturnType<typeof requireStaffApi>>;
const denied = (r: Gate) => (r as { error?: Response }).error;

const T = '00000000-0000-4000-8000-0000000000a1';
const login = (role: string, tenant: string | null = T) => {
  state.user = { id: 'u1' };
  state.profile = { role, tenant_id: tenant };
  state.tenant = { platform_plan: 'growth', trial_ends_at: null };
};

beforeEach(() => {
  process.env.NEXT_PUBLIC_SUPABASE_URL = 'http://localhost';
  process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY = 'anon';
  state.user = null;
  state.profile = null;
  state.tenant = null;
});

describe('requireStaffApi', () => {
  it('401 when nobody is logged in', async () => {
    const res = await requireStaffApi();
    expect(denied(res)?.status).toBe(401);
  });

  it.each(['admin', 'manager'])('lets a %s through with their gym', async (role) => {
    login(role);
    const res = await requireStaffApi();
    expect(denied(res)).toBeUndefined();
    expect('profile' in res && res.profile).toEqual({ role, tenant_id: T });
  });

  it.each(['coach', 'member'])('403 for a %s: staff routes (bookings, payments) are admin/manager only', async (role) => {
    login(role);
    const res = await requireStaffApi();
    expect(denied(res)?.status).toBe(403);
  });

  it('403 when the user has no profile', async () => {
    state.user = { id: 'ghost' };
    const res = await requireStaffApi();
    expect(denied(res)?.status).toBe(403);
  });

  it('write routes are locked (403 trial_readonly) once the trial has ended; read/booking routes are not', async () => {
    login('admin');
    state.tenant = { platform_plan: 'trial', trial_ends_at: '2020-01-01T00:00:00Z' };
    const write = await requireStaffApi({ write: true });
    expect(denied(write)?.status).toBe(403);
    expect(await denied(write)?.json()).toEqual({ error: 'trial_readonly' });
    // Andres's decision (2026-11-30): bookings and desk payments stay open for expired-trial gyms.
    expect(denied(await requireStaffApi())).toBeUndefined();
  });

  it('write routes work during a live trial and on a paid plan', async () => {
    login('admin');
    state.tenant = { platform_plan: 'trial', trial_ends_at: '2099-01-01T00:00:00Z' };
    expect(denied(await requireStaffApi({ write: true }))).toBeUndefined();
    state.tenant = { platform_plan: 'growth', trial_ends_at: null };
    expect(denied(await requireStaffApi({ write: true }))).toBeUndefined();
  });
});
