const { defineConfig } = require('@playwright/test');

const baseURL = 'http://127.0.0.1:4002';

module.exports = defineConfig({
  outputDir: 'test-results',
  forbidOnly: true,
  // Run public reads alongside site.spec.js. Keep all fixture writes in that one file.
  fullyParallel: false,
  workers: 2,
  reporter: 'list',
  use: {
    baseURL,
    browserName: 'chromium',
    trace: 'retain-on-failure',
  },
  webServer: {
    command: process.env.DOODLEX_PRECOMPILED === '1'
      ? 'mix run --no-compile --no-start --no-halt test/browser/server.exs'
      : 'mix run --no-start --no-halt test/browser/server.exs',
    cwd: '../..',
    env: { MIX_ENV: 'test' },
    url: baseURL + '/health',
    reuseExistingServer: false,
  },
});
