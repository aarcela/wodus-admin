import { test, expect, bypassHeaders, gymPath } from './fixtures';
import { env } from './env';

test.describe('admin login', () => {
  test('the saved session opens the dashboard of the test gym', async ({ page }) => {
    await page.goto(gymPath('/dashboard'));
    await expect(page).toHaveURL(new RegExp(`/${env('E2E_GYM_SLUG')}/dashboard`));
    await expect(page.getByRole('heading', { name: /^today$/i }).first()).toBeVisible();
  });

  test('staff API answers 401 without a session', async ({ playwright }) => {
    const anonymous = await playwright.request.newContext({ baseURL: env('E2E_BASE_URL'), extraHTTPHeaders: bypassHeaders() });
    const res = await anonymous.post('/api/admin/bookings', { data: { classId: 'x', userId: 'y' } });
    expect(res.status()).toBe(401);
    await anonymous.dispose();
  });

  test.describe('wrong password', () => {
    test.use({ storageState: { cookies: [], origins: [] } });

    test('stays on the login page and shows no dashboard', async ({ page }) => {
      let leftForDashboard = false;
      await page.route(
        (url) => url.hostname.endsWith('getwodus.com'),
        (route) => {
          if (route.request().isNavigationRequest()) leftForDashboard = true;
          return route.abort();
        },
      );
      await page.goto(gymPath());
      await page.locator('#login-email').fill(env('E2E_ADMIN_EMAIL'));
      await page.locator('#login-password').fill(`${env('E2E_ADMIN_PASSWORD')}-wrong`);
      await page.getByRole('button', { name: /^sign in$/i }).click();
      await expect(page.locator('#login-email')).toBeVisible();
      await expect(page.getByRole('button', { name: /^sign in$/i })).toBeEnabled();
      await page.waitForTimeout(1500);
      expect(leftForDashboard).toBe(false);
    });
  });
});
