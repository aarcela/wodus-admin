import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vitest/config';

export default defineConfig({
  resolve: {
    alias: { '@': fileURLToPath(new URL('./', import.meta.url)) },
  },
  test: {
    include: ['tests/**/*.test.ts'],
    environment: 'node',
    // The PGlite suites do real database work; a slow CI runner should not turn that into a flaky 5 s timeout.
    testTimeout: 30000,
  },
});
