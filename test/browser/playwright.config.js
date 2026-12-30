const { defineConfig } = require('@playwright/test');

const baseURL = 'http://127.0.0.1:4002';

module.exports = defineConfig({
  outputDir: 'test-results',
  forbidOnly: true,
  // Each mutating workflow owns its roster. SQLite serializes through one connection.
  fullyParallel: true,
  workers: 3,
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
