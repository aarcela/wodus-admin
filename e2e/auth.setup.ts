import { test as setup, expect } from './fixtures';
import { env } from './env';
import { gymPath } from './fixtures';

const STATE = 'e2e/.auth/admin.json';

// "Admin login": signs in through the real login page of the test gym on the preview deployment and saves the
// session for the other tests. The login page ends with a redirect to https://<slug>.getwodus.com/dashboard
// (a preview has no gym sub-domain), so that navigation is blocked and only checked for.
setup('admin login', async ({ page }) => {
  const slug = env('E2E_GYM_SLUG');
  let redirectedTo: string | null = null;
  await page.route(
    (url) => url.hostname.endsWith('getwodus.com'),
    (route) => {
      if (route.request().isNavigationRequest()) {
        redirectedTo = route.request().url();
        return route.abort();
      }
      return route.continue();
    },
  );

  await page.goto(gymPath());
  await page.locator('#login-email').fill(env('E2E_ADMIN_EMAIL'));
  await page.locator('#login-password').fill(env('E2E_ADMIN_PASSWORD'));
  await page.getByRole('button', { name: /^sign in$/i }).click();

  // Signed in = the app tried to leave for the gym's own dashboard address.
  await expect.poll(() => redirectedTo, { message: 'login should redirect to the gym dashboard' }).not.toBeNull();
  expect(redirectedTo).toContain(`${slug}.`);

  // The session cookie is on the preview host: the dashboard opens and shows the staff shell.
  await page.goto(gymPath('/dashboard'));
  await expect(page.getByRole('heading', { name: /^today$/i }).first()).toBeVisible();
  await page.context().storageState({ path: STATE });
});
