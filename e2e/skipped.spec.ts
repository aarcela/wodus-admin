import { test } from '@playwright/test';
import { missingEnv } from './env';

// Only ever run when secrets are missing (see playwright.config.ts): reports "skipped", never "failed".
test('admin E2E (skipped: not configured)', () => {
  test.skip(true, `E2E secrets/variables not set: ${missingEnv().join(', ')}`);
});
