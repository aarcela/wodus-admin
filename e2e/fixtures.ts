import { test as base, expect, type Page } from '@playwright/test';
import { env } from './env';

/** Header Vercel needs to let automation through "Deployment Protection". */
export const bypassHeaders = () => ({
  'x-vercel-protection-bypass': env('VERCEL_AUTOMATION_BYPASS_SECRET'),
  'x-vercel-set-bypass-cookie': 'true',
});

export const gymPath = (path = '') => `/${env('E2E_GYM_SLUG')}${path}`;

export const test = base.extend({
  context: async ({ context }, provide) => {
    const origin = new URL(env('E2E_BASE_URL')).origin;
    // Only requests to the preview itself get the header (Supabase and other origins must not see it: CORS).
    await context.route(`${origin}/**`, (route) => route.continue({ headers: { ...route.request().headers(), ...bypassHeaders() } }));
    // The app shows Spanish unless the browser says otherwise.
    await context.addInitScript(() => {
      try {
        localStorage.setItem('language', 'en');
      } catch {
        /* storage not available on this page */
      }
    });
    await provide(context);
  },
});

export { expect };

/** Calls an API route of the preview with the browser's login cookie (page.request does not go through context.route). */
export async function apiPost(page: Page, path: string, data: unknown) {
  return page.request.post(path, { data, headers: bypassHeaders() });
}
