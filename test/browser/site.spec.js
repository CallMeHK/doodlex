const { test, expect, connected } = require('./support');

test('players join by alias and hit points sync between two open views', { tag: '@p0' }, async ({ page, context }) => {
  await page.goto('/');
  await page.getByRole('link', { name: 'D&D Party Tracker' }).click();
  await connected(page);
  await page.getByLabel('Session Alias').fill('missing');
  await page.getByRole('button', { name: 'Join Session' }).click();
  await expect(page.getByText('Could not fetch session, try again')).toBeVisible();
  await page.getByLabel('Session Alias').fill('north');
  await page.getByRole('button', { name: 'Join Session' }).click();
  await expect(page.getByRole('heading', { name: 'Northbound' })).toBeVisible();
  await connected(page);
  const card = page.locator('.character-card').filter({ hasText: 'Pip' });
  const detail = await context.newPage();
  await detail.goto(page.url());
  await connected(detail);
  await detail.locator('.character-card summary').click();
  await detail.getByRole('link', { name: 'Go to Character' }).click();
  await connected(detail);

  await detail.getByRole('button', { name: '5 Damage' }).click();
  await expect(card.locator('.hp')).toHaveText('7 / 12');
  await card.locator('summary').click();
  await card.getByRole('link', { name: 'Toggle HP Buttons' }).click();
  await card.getByRole('button', { name: '+1', exact: true }).click();
  await expect(detail.locator('.hp')).toHaveText('8 / 12');
  await detail.reload();
  await connected(detail);
  await expect(detail.locator('.hp')).toHaveText('8 / 12');

  await detail.getByRole('button', { name: 'Heal 10' }).click();
  await expect(card.locator('.hp')).toHaveText('12 / 12');

  await page.goto('/party-tracker');
  await expect(page.getByRole('link', { name: 'Northbound' })).toBeVisible();
});

test('a GM can create and rename a campaign, then log out', { tag: '@p1' }, async ({ page }) => {
  await page.goto('/users/log_in');
  await connected(page);
  await page.getByLabel('Email').fill('gm@example.test');
  await page.getByLabel('Password', { exact: true }).fill('test-only-password');
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page).toHaveURL('/');
  await page.getByRole('link', { name: 'D&D Party Tracker' }).click();
  await page.getByRole('link', { name: 'Create a session' }).click();
  await connected(page);
  await page.getByLabel('Session name').fill('Seaward');
  await page.getByLabel('Session Description').fill('An ocean crossing');
  await page.getByLabel('Session Alias').fill('seaward');
  await page.getByRole('button', { name: 'Create Session' }).click();
  await expect(page.getByRole('heading', { name: 'Seaward' })).toBeVisible();
  await connected(page);
  const roster = page.url();
  const watcher = await page.context().newPage();
  await watcher.goto(roster);
  await connected(watcher);
  await watcher.getByText('Invite & presence').click();
  await expect(watcher.locator('#invite b')).toHaveText('seaward');
  await watcher.evaluate(() => {
    Object.defineProperty(navigator, 'clipboard', {value: {writeText: async text => { window.copied = text; }}});
  });
  await page.locator('.session-header summary').click();
  await page.getByRole('link', { name: 'Edit Session' }).click();
  await connected(page);
  await page.getByLabel('Session name').fill('Landfall');
  await page.getByLabel('Session Alias').fill('landfall');
  await page.getByLabel('Session Description').fill('A new shore');
  await page.getByRole('button', { name: 'Save Changes' }).click();
  await expect(page).toHaveURL(roster);
  await expect(watcher.locator('#invite b')).toHaveText('landfall');
  await expect(watcher.getByText('A new shore')).toBeVisible();
  await watcher.getByText('Copy alias').click();
  await expect.poll(() => watcher.evaluate(() => window.copied)).toBe('landfall');
  await watcher.close();
  await expect(page.getByRole('heading', { name: 'Landfall' })).toBeVisible();
  await connected(page);
  await page.getByRole('link', { name: 'Menu' }).click();
  await page.getByRole('link', { name: 'Log out' }).click();
  await expect(page).toHaveURL('/');
  await page.goto('/party-tracker/session/all');
  await expect(page).toHaveURL('/');
});

test('a guest can create, edit and delete a character on a shared roster', { tag: '@p1' }, async ({ page }) => {
  await page.goto('/party-tracker');
  await connected(page);
  await page.getByLabel('Session Alias').fill('south');
  await page.getByRole('button', { name: 'Join Session' }).click();
  await expect(page.getByRole('heading', { name: 'Southbound' })).toBeVisible();
  await connected(page);
  const roster = page.url();
  const watcher = await page.context().newPage();
  await watcher.goto(roster);
  await connected(watcher);
  const card = watcher.locator('.character-card');
  await page.locator('.session-header summary').click();
  await page.getByRole('link', { name: 'Create Character' }).click();
  await connected(page);
  for (const [label, value] of Object.entries({
    Name: 'Aster',
    Class: 'Bard',
    Heritage: 'Elf',
    'Picture URL': '/images/beer-mug-icon.svg',
    Level: '2',
    'Max HP': '18',
    'Armor Class (AC)': '14',
    'Class Save DC (CDC)': '12',
  })) {
    await page.getByLabel(label, { exact: true }).fill(value);
  }
  await page.getByRole('button', { name: 'Create Character' }).click();
  await expect(page.getByRole('heading', { name: 'Aster' })).toBeVisible();
  await connected(page);
  await expect(page.locator('.hp')).toHaveText('18 / 18');
  await expect(card).toContainText('Aster');
  await page.getByRole('button', { name: '5 Damage' }).click();
  await expect(card.locator('.hp')).toHaveText('13 / 18');
  await page.locator('.char-header summary').click();
  await page.getByRole('link', { name: 'Edit Character' }).click();
  await connected(page);
  await page.getByLabel('Name', { exact: true }).fill('Fern');
  await page.getByLabel('Max HP').fill('10');
  await page.getByRole('button', { name: 'Save Changes' }).click();
  await expect(card).toContainText('Fern');
  await expect(card.locator('.hp')).toHaveText('10 / 10');
  await expect(page.getByRole('heading', { name: 'Fern' })).toBeVisible();
  await connected(page);
  await page.locator('.char-header summary').click();
  await page.getByRole('link', { name: 'Delete Character' }).click();
  const confirm = page.getByRole('dialog');
  await expect(confirm).toContainText('Move Fern to the recycle bin?');
  await confirm.getByRole('button', { name: 'Delete Character' }).click();
  await expect(page).toHaveURL(roster);
  await expect(card).toHaveCount(0);
  await page.reload();
  await expect(page.getByRole('heading', { name: 'Southbound' })).toBeVisible();
  await expect(page.locator('.character-card')).toHaveCount(0);
});

test('a failed login keeps the email and clears the password', { tag: '@p2' }, async ({ page }) => {
  await page.goto('/users/log_in');
  await connected(page);
  await page.getByLabel('Email').fill('gm@example.test');
  await page.getByLabel('Password', { exact: true }).fill('incorrect');
  await page.getByRole('button', { name: 'Sign in' }).click();
  await expect(page.getByText('Invalid email or password')).toBeVisible();
  await expect(page.getByLabel('Email')).toHaveValue('gm@example.test');
  await expect(page.getByLabel('Password', { exact: true })).toHaveValue('');
  await page.goto('/users/settings');
  await expect(page).toHaveURL('/users/log_in');
});

test('canceling character deletion leaves the character accessible', { tag: '@p3' }, async ({ page }) => {
  await page.goto('/party-tracker');
  await connected(page);
  await page.getByLabel('Session Alias').fill('west');
  await page.getByRole('button', { name: 'Join Session' }).click();
  await page.locator('.character-card summary').click();
  await page.getByRole('link', { name: 'Go to Character' }).click();
  await connected(page);
  await page.locator('.char-header summary').click();
  await page.getByRole('link', { name: 'Delete Character' }).click();
  const confirm = page.getByRole('dialog');
  await confirm.getByRole('button', { name: 'Cancel' }).click();
  await expect(confirm).toBeHidden();
  await page.reload();
  await connected(page);
  await expect(page.getByRole('heading', { name: 'Pip' })).toBeVisible();
});

test('the home banner loads at each responsive size', { tag: '@p4' }, async ({ page }) => {
  for (const [width, size] of [[375, 450], [800, 700], [1200, 1200]]) {
    await page.setViewportSize({ width, height: 812 });
    await page.goto('/');
    const banner = page.getByAltText('Ty and his shelties');
    await banner.evaluate(image => image.decode());
    expect(await banner.evaluate(image => image.currentSrc)).toContain(`/images/ty-dogs-banner-${size}.jpg`);
  }
});

test('both CSS profiles keep responsive controls and icon masks', { tag: '@p2' }, async ({ page }) => {
  for (const width of [390, 1280]) {
    await page.setViewportSize({ width, height: 900 });
    for (const url of ['/users/log_in', '/party-tracker']) {
      await page.goto(url);
      await connected(page);
      const input = page.locator('form input:not([type=hidden])').first();
      await expect(input).toBeVisible();
      const bounds = await input.boundingBox();
      expect(bounds.x).toBeGreaterThanOrEqual(0);
      expect(bounds.x + bounds.width).toBeLessThanOrEqual(width);
      expect(bounds.height).toBeGreaterThanOrEqual(36);
      const mask = await page.evaluate(() => {
        const icon = document.createElement('span');
        icon.className = 'hero-arrow-path';
        document.body.append(icon);
        const value = getComputedStyle(icon).maskImage;
        icon.remove();
        return value;
      });
      expect(mask).toContain('data:image/svg+xml');
    }
  }
});
