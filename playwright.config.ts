import { defineConfig, devices } from '@playwright/test';
import { missingEnv } from './e2e/env';

// End-to-end tests of the admin app, run against a Vercel preview deployment (see .github/workflows/e2e-preview.yml).
// When any required secret is missing the suite does NOT fail: a single placeholder test is reported as skipped.
const missing = missingEnv();
const baseURL = process.env.E2E_BASE_URL?.trim();

export default defineConfig({
  testDir: './e2e',
  outputDir: './test-results',
  // Tests share one test gym and one athlete, so they run one after the other.
  fullyParallel: false,
  workers: 1,
  retries: process.env.CI ? 1 : 0,
  timeout: 60_000,
  expect: { timeout: 15_000 },
  forbidOnly: !!process.env.CI,
  reporter: process.env.CI ? [['list'], ['html', { open: 'never', outputFolder: 'playwright-report' }]] : 'list',
  use: {
    baseURL,
    locale: 'en-US',
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
    viewport: { width: 1360, height: 900 },
  },
  projects:
    missing.length > 0
      ? [{ name: 'skipped', testMatch: /skipped\.spec\.ts/ }]
      : [
          { name: 'setup', testMatch: /auth\.setup\.ts/ },
          {
            name: 'chromium',
            testMatch: /.*\.spec\.ts/,
            testIgnore: /skipped\.spec\.ts/,
            use: { ...devices['Desktop Chrome'], viewport: { width: 1360, height: 900 }, storageState: 'e2e/.auth/admin.json' },
            dependencies: ['setup'],
          },
        ],
});
