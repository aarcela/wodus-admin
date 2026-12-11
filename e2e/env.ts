// Everything the E2E suite needs from the environment. In CI these come from GitHub secrets plus the
// preview URL of the deployment; see "End-to-end tests" in README.md.
export const REQUIRED_ENV = [
  'E2E_BASE_URL', // the Vercel preview URL (set by the workflow from the deployment event)
  'VERCEL_AUTOMATION_BYPASS_SECRET', // sent as x-vercel-protection-bypass
  'E2E_ADMIN_EMAIL',
  'E2E_ADMIN_PASSWORD',
  'E2E_GYM_SLUG', // slug of the dedicated test gym, must start with "e2e"
  'E2E_ATHLETE_NAME', // full name of the test athlete (role member, active plan), must start with "E2E"
  'E2E_SUPABASE_URL', // same value as NEXT_PUBLIC_SUPABASE_URL of the preview
  'E2E_SUPABASE_ANON_KEY', // same value as NEXT_PUBLIC_SUPABASE_ANON_KEY of the preview
] as const;

export type E2eEnvName = (typeof REQUIRED_ENV)[number];

export const missingEnv = (): E2eEnvName[] => REQUIRED_ENV.filter((name) => !process.env[name]?.trim());

export function env(name: E2eEnvName): string {
  const value = process.env[name]?.trim();
  if (!value) throw new Error(`Missing ${name}`);
  return value;
}

/** Marker of the test payment the payment test approves and then puts back to pending. */
export const TEST_PAYMENT_METHOD = 'E2E test';
