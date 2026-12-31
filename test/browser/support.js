const { test: base, expect } = require('@playwright/test');
const path = require('node:path');

async function servePico(context) {
  // Keep the CDN out of the checks. The application bundles still come from Phoenix.
  for (const [major, version] of [[1, '1.5.13'], [2, '2.1.1']]) {
    await context.route(
      `https://cdn.jsdelivr.net/npm/@picocss/pico@${version}/css/pico.min.css`,
      route => route.fulfill({
        path: path.join(__dirname, `node_modules/pico${major}/css/pico.min.css`),
        contentType: 'text/css',
      }),
    );
  }
}

const test = base.extend({
  observer: async ({ browser }, use) => {
    const context = await browser.newContext();
    try {
      await servePico(context);
      const page = await context.newPage();
      await use(page);
      expect(await page.pageErrors()).toEqual([]);
    } finally {
      await context.close();
    }
  },
  context: async ({ context }, use, info) => {
    const priorities = info.tags.filter(tag => /^@p[0-4]$/.test(tag));
    expect(priorities, 'Give each test exactly one priority from @p0 to @p4').toHaveLength(1);
    if (info.project.name === 'production') {
      expect(info.tags).toContain('@prod');
      expect(['@p0', '@p1']).toContain(priorities[0]);
    }

    await servePico(context);
    await use(context);
    for (const page of context.pages()) {
      expect(await page.pageErrors()).toEqual([]);
    }
  },
});

async function connected(page) {
  await expect(page.locator('[data-phx-main].phx-connected')).toBeVisible();
}

module.exports = { test, expect, connected };
