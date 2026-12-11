// Access to the dedicated test gym through Supabase, signed in as the E2E admin (so Row Level Security applies,
// exactly like the app). Used to find the test data, to verify results, and to clean up whatever a test created.
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { env } from './env';
import { parseGymTimezone } from '../lib/gym-timezone';

export interface TestGym {
  db: SupabaseClient;
  tenantId: string;
  slug: string;
  timezone: string;
  athlete: { id: string; full_name: string };
}

/**
 * Signs in and checks that we are really inside the test gym, so a wrong secret can never point the suite at a real gym:
 * the slug must start with "e2e", the admin must belong to that gym, and the athlete's name must start with "E2E".
 */
export async function openTestGym(): Promise<TestGym> {
  const slug = env('E2E_GYM_SLUG');
  if (!/^e2e/i.test(slug)) throw new Error(`Refusing to run: E2E_GYM_SLUG "${slug}" does not start with "e2e".`);
  const athleteName = env('E2E_ATHLETE_NAME');
  if (!/^e2e/i.test(athleteName)) throw new Error(`Refusing to run: E2E_ATHLETE_NAME "${athleteName}" does not start with "E2E".`);

  const db = createClient(env('E2E_SUPABASE_URL'), env('E2E_SUPABASE_ANON_KEY'), {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: auth, error: authError } = await db.auth.signInWithPassword({
    email: env('E2E_ADMIN_EMAIL').toLowerCase(),
    password: env('E2E_ADMIN_PASSWORD'),
  });
  if (authError || !auth.user) throw new Error(`E2E admin sign-in failed: ${authError?.message ?? 'no user'}`);

  const { data: me, error: meError } = await db.from('profiles').select('role, tenant_id').eq('id', auth.user.id).single();
  if (meError || !me?.tenant_id) throw new Error(`E2E admin has no gym: ${meError?.message ?? 'tenant_id is empty'}`);
  if (me.role !== 'admin' && me.role !== 'manager') throw new Error(`E2E admin must be admin or manager, got "${me.role}".`);

  const { data: tenant, error: tenantError } = await db.from('tenants').select('id, slug, settings').eq('id', me.tenant_id).single();
  if (tenantError || !tenant) throw new Error(`Cannot read the test gym: ${tenantError?.message}`);
  if (tenant.slug !== slug) throw new Error(`The E2E admin belongs to gym "${tenant.slug}", not "${slug}".`);

  const { data: athletes, error: athleteError } = await db
    .from('profiles')
    .select('id, full_name')
    .eq('tenant_id', tenant.id)
    .eq('role', 'member')
    .eq('full_name', athleteName);
  if (athleteError) throw new Error(`Cannot read the test athlete: ${athleteError.message}`);
  if (athletes?.length !== 1) throw new Error(`Expected exactly one member named "${athleteName}" in ${slug}, found ${athletes?.length ?? 0}.`);

  return {
    db,
    tenantId: tenant.id,
    slug,
    timezone: parseGymTimezone(tenant.settings),
    athlete: athletes[0],
  };
}

/** YYYY-MM-DD of an instant in the gym's time zone (the attendance page takes ?date= in gym time). */
export function gymDate(iso: string, timezone: string): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone: timezone, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(iso));
}

export interface TestClass {
  id: string;
  start_time: string;
  date: string;
}

/**
 * The next class (1 hour to 7 days ahead) of the test gym that is not cancelled, has a free seat and where the
 * test athlete has no booking yet.
 */
export async function findFreeClass(gym: TestGym): Promise<TestClass> {
  const from = new Date(Date.now() + 60 * 60 * 1000).toISOString();
  const to = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString();
  const { data: classes, error } = await gym.db
    .from('classes')
    .select('id, start_time, max_capacity')
    .eq('tenant_id', gym.tenantId)
    .eq('is_cancelled', false)
    .gte('start_time', from)
    .lte('start_time', to)
    .order('start_time')
    .limit(30);
  if (error) throw new Error(`Cannot read classes: ${error.message}`);
  if (!classes?.length) throw new Error('The test gym has no class in the next 7 days. Create one (see README, "End-to-end tests").');

  const ids = classes.map((c) => c.id);
  const { data: bookings, error: bookingError } = await gym.db
    .from('bookings')
    .select('class_id, user_id, status')
    .in('class_id', ids)
    .in('status', ['booked', 'attended']);
  if (bookingError) throw new Error(`Cannot read bookings: ${bookingError.message}`);

  for (const cls of classes) {
    const rows = (bookings ?? []).filter((b) => b.class_id === cls.id);
    const taken = rows.length;
    const athleteIn = rows.some((b) => b.user_id === gym.athlete.id);
    if (!athleteIn && taken < (cls.max_capacity ?? 0)) {
      return { id: cls.id, start_time: cls.start_time, date: gymDate(cls.start_time, gym.timezone) };
    }
  }
  throw new Error('No class in the next 7 days has a free seat without the test athlete in it.');
}

export async function athleteBooking(gym: TestGym, classId: string) {
  const { data, error } = await gym.db.from('bookings').select('id, status').eq('class_id', classId).eq('user_id', gym.athlete.id);
  if (error) throw new Error(`Cannot read bookings: ${error.message}`);
  return data ?? [];
}

/** Removes any booking of the test athlete in this class (cleanup; safe to call when there is none). */
export async function deleteAthleteBooking(gym: TestGym, classId: string) {
  const { error } = await gym.db.from('bookings').delete().eq('class_id', classId).eq('user_id', gym.athlete.id);
  if (error) throw new Error(`Cleanup failed (delete booking): ${error.message}`);
}
