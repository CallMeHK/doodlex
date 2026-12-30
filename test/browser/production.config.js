const { defineConfig } = require('@playwright/test');
const fs = require('node:fs');
const path = require('node:path');

const siteFile = path.resolve(__dirname, '../../.local-ops/site-url');
const site = process.env.DOODLEX_URL || (fs.existsSync(siteFile) && fs.readFileSync(siteFile, 'utf8').trim());
if (!site) throw new Error('Set DOODLEX_URL or create .local-ops/site-url with your HTTPS origin.');
const url = new URL(site);
if (url.protocol !== 'https:' || site.replace(/\/$/, '') !== url.origin) {
  throw new Error('Expected an HTTPS origin without a password, path, query or fragment.');
}

module.exports = defineConfig({
  name: 'production',
  outputDir: 'test-results/production',
  testMatch: '**/public.spec.js',
  grep: /(?=.*@prod\b)(?=.*@p[01]\b)/,
  forbidOnly: true,
  fullyParallel: true,
  workers: 6,
  reporter: 'list',
  use: {
    baseURL: url.origin,
    browserName: 'chromium',
    serviceWorkers: 'block',
    trace: 'off',
  },
});
