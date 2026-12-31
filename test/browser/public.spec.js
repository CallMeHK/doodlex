// Runs locally and against the live site. Never submit forms or visit campaign links here.
const { test, expect, connected } = require('./support');
const fs = require('node:fs');
const path = require('node:path');

const pages = new Set([
  '/', '/health', '/resume', '/party-tracker', '/party-tracker/session/all',
  '/users/log_in', '/users/reset_password', '/users/settings', '/favicon.ico',
]);

test.beforeEach(async ({ context, baseURL }) => {
  const origin = new URL(baseURL).origin;
  await context.route('**/*', route => {
    const request = route.request();
    const url = new URL(request.url());
    if (request.method() !== 'GET') return route.abort('blockedbyclient');
    // The only third-party requests allowed are fulfilled locally by support.js.
    if (url.origin === 'https://cdn.jsdelivr.net' &&
        /^\/npm\/@picocss\/pico@(?:1\.5\.13|2\.1\.1)\/css\/pico\.min\.css$/.test(url.pathname) && !url.search) {
      return route.fallback();
    }
    const asset = /^\/(assets|images|fonts)\//.test(url.pathname);
    if (url.origin !== origin || !(pages.has(url.pathname) || asset)) {
      return route.abort('blockedbyclient');
    }
    return route.continue();
  });
});

test('uncached health page reports the release and a working database', { tag: ['@p0', '@prod'] }, async ({ page }, info) => {
  const response = await page.goto('/health');
  expect(response.status()).toBe(200);
  expect(response.headers()['content-type']).toContain('text/html');
  expect(response.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('heading', { name: 'All systems operational' })).toBeVisible();
  await expect(page.getByText('Connected', { exact: true })).toBeVisible();
  const version = page.locator('#app-version');
  await expect(version).toBeVisible();
  await expect(version).toHaveText(/^\d+\.\d+\.\d+$/);
  const expected = info.project.name === 'production'
    ? process.env.DOODLEX_EXPECTED_VERSION
    : fs.readFileSync(path.resolve(__dirname, '../../VERSION'), 'utf8').trim();
  if (expected) await expect(version).toHaveText(expected);
  await page.getByRole('link', { name: 'Check again' }).click();
  await expect(page.locator('time')).toContainText('UTC');
});

test('home links to a connected public tracker', { tag: ['@p0', '@prod'] }, async ({ page }) => {
  const response = await page.goto('/');
  expect(response.status()).toBe(200);
  await page.getByRole('link', { name: 'D&D Party Tracker' }).click();
  await expect(page).toHaveURL('/party-tracker');
  await connected(page);
  await expect(page.getByLabel('Session Alias')).toBeEditable();
  await expect(page.getByRole('button', { name: 'Join Session' })).toBeEnabled();
});

test('mobile health navigation leads to the résumé', { tag: ['@p1', '@prod'] }, async ({ page }) => {
  await page.setViewportSize({ width: 375, height: 812 });
  await page.goto('/health');
  await page.getByRole('link', { name: 'Home' }).click();
  await page.getByRole('link', { name: 'Resume stuff' }).click();
  await expect(page).toHaveURL('/resume');
  await expect(page.getByRole('heading', { name: 'Technical Skills' })).toBeVisible();
});

test('login and password recovery connect without submitting', { tag: ['@p1', '@prod'] }, async ({ page }) => {
  await page.goto('/users/log_in');
  await connected(page);
  await expect(page.getByLabel('Email')).toBeEditable();
  await expect(page.getByLabel('Password', { exact: true })).toHaveAttribute('type', 'password');
  await page.getByRole('link', { name: 'Forgot your password?' }).click();
  await expect(page).toHaveURL('/users/reset_password');
  await connected(page);
  await expect(page.getByRole('button', { name: 'Send password reset instructions' })).toBeVisible();
});

test('anonymous users are redirected from private pages', { tag: ['@p0', '@prod'] }, async ({ page }) => {
  for (const [path, destination] of [['/users/settings', '/users/log_in'], ['/party-tracker/session/all', '/']]) {
    const response = await page.goto(path);
    expect(response.status()).toBe(200);
    expect(response.request().redirectedFrom()).not.toBeNull();
    await expect(page).toHaveURL(destination);
  }
});

test('both layouts serve working JS and CSS bundles', { tag: ['@p1', '@prod'] }, async ({ page }, info) => {
  const fingerprint = info.project.name === 'production' ? '-[a-f0-9]{32}' : '';
  for (const [path, css] of [['/party-tracker', 'utilities'], ['/users/log_in', 'app']]) {
    const assets = new Map();
    const collect = response => {
      const url = new URL(response.url());
      if (url.origin === new URL(page.url()).origin && url.pathname.startsWith('/assets/')) {
        assets.set(url.pathname, response);
      }
    };
    page.on('response', collect);
    await page.goto(path);
    await connected(page);
    page.off('response', collect);
    for (const [name, ext, type] of [['app', 'js', 'javascript'], [css, 'css', 'text/css']]) {
      const file = new RegExp(`^/assets/${name}${fingerprint}[.]${ext}$`);
      const match = [...assets.keys()].find(key => file.test(key));
      expect(match, `Expected ${file} on ${path}`).toBeDefined();
      const response = assets.get(match);
      expect(response.status()).toBe(200);
      expect(response.headers()['content-type']).toContain(type);
      expect((await response.body()).length).toBeGreaterThan(0);
    }
  }
});
