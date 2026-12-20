// Shared switchboard for the route tests. Each test file mocks `@/lib/supabase-admin` and
// `@/lib/require-staff-api` with thin proxies that read from here, so a test can pick the database
// client and the "logged-in staff" per test without re-importing the route.
import { NextResponse } from 'next/server';
import { U, T1 } from '../../sql/helpers/prod-db';
import type { PgSupabase } from './pg-supabase';

type StaffAuth =
  | { error: NextResponse }
  | { supabase: unknown; user: { id: string }; profile: { role: string; tenant_id: string | null } };

export const routeEnv: { admin: PgSupabase | null; staff: StaffAuth | null } = { admin: null, staff: null };

export const asStaff = (id: string, tenantId: string | null = T1, role = 'admin'): StaffAuth => ({
  supabase: null,
  user: { id },
  profile: { role, tenant_id: tenantId },
});
export const adminOfGym1 = () => asStaff(U.admin1, T1, 'admin');
export const adminOfGym2 = () => asStaff(U.admin2, '00000000-0000-4000-8000-0000000000a2', 'admin');
export const notLoggedIn = (): StaffAuth => ({ error: NextResponse.json({ error: 'Unauthorized' }, { status: 401 }) });

/** Calls a route handler with a JSON body, the way Next would. */
export async function call(
  handler: (req: Request) => Promise<Response | undefined>,
  body: unknown,
  method = 'POST',
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
): Promise<{ status: number; json: Record<string, any> }> {
  const res = await handler(new Request('http://test.local/api', {
    method,
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify(body),
  }));
  if (!res) throw new Error('route returned nothing');
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  return { status: res.status, json: (await res.json()) as Record<string, any> };
}
