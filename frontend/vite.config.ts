// SPDX-License-Identifier: GPL-3.0-or-later
import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vitest/config';

export default defineConfig({
  build: {
    outDir: fileURLToPath(new URL('../Koha/Plugin/Waitspan/assets', import.meta.url)),
    emptyOutDir: true,
    target: 'es2022',
    modulePreload: { polyfill: false },
    rolldownOptions: {
      input: { waitspan: fileURLToPath(new URL('src/main.ts', import.meta.url)) },
      // A content hash in the name: a new build gets a new URL, so browsers never keep an old script.
      output: { entryFileNames: '[name]-[hash].js' },
    },
  },
  test: {
    environment: 'jsdom',
    include: ['test/**/*.test.ts'],
    coverage: {
      provider: 'v8',
      include: ['src/**/*.ts'],
      exclude: ['src/main.ts'],
      thresholds: { lines: 90, functions: 90, branches: 85, statements: 90 },
    },
  },
});
