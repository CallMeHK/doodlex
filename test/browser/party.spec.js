const { test, expect, connected } = require('./support');

async function join(page, alias) {
  await page.goto('/party-tracker');
  await connected(page);
  await page.getByLabel('Session Alias').fill(alias);
  await page.getByRole('button', { name: 'Join Session' }).click();
  await expect(page.getByRole('heading', { name: alias, exact: true })).toBeVisible();
  await connected(page);
}

test('custom combat, presence and shared supplies sync across players', { tag: '@p1' }, async ({page,context}) => {
  await join(page, 'battle');
  const peer = await context.newPage();
  await peer.goto(page.url());
  await connected(peer);
  await page.getByText('Invite & presence').click();
  await expect(page.getByAltText('Invitation QR code')).toHaveAttribute('src', /^data:image/);
  await context.grantPermissions(['clipboard-write', 'clipboard-read']);
  for (const [label, expected] of [['Copy invitation link', page.url()], ['Copy alias', 'battle']]) {
    await page.getByText(label).click();
    await expect.poll(() => page.evaluate(() => navigator.clipboard.readText())).toBe(expected);
  }
  await page.getByText('Copy QR code').click();
  await expect.poll(() => page.evaluate(async () => (await navigator.clipboard.read())[0].types)).toContain('image/png');
  await page.getByLabel('Display name').fill('Reed');
  await page.getByText('Set name').click();
  await expect(peer.getByText(/2 online.*Reed/)).toBeVisible();
  await page.getByText('HP & combat').click();
  const amount = page.getByLabel('HP amount');
  await amount.fill('7');
  await page.getByLabel('HP action').selectOption('temporary');
  await page.getByText('Apply').click();
  await expect(peer.getByText('+7 temporary HP')).toBeVisible();
  await amount.fill('15');
  await page.getByLabel('HP action').selectOption('damage');
  await page.getByText('Apply').click();
  await expect(peer.locator('.hp')).toHaveText('4 / 12');
  await page.getByText('Undo last HP change').click();
  await expect(peer.locator('.hp')).toHaveText('12 / 12');
  await page.getByLabel('Condition', {exact:true}).fill('Prone');
  await page.getByText('Toggle condition').click();
  await expect(peer.getByText('Prone',{exact:true})).toBeVisible();
  await page.getByText('Start encounter').click();
  await expect(peer.getByText('Current turn')).toBeVisible();
  await page.getByText('Party inventory').click();
  await page.getByLabel('Gold, equipment or loot').fill('Gold');
  await page.getByLabel('New quantity').fill('37');
  await page.getByText('Set quantity').click();
  await peer.getByText('Party inventory').click();
  await expect(peer.getByText('Gold × 37',{exact:true})).toBeVisible();
  await page.getByText('Party journal',{exact:true}).click();
  await page.getByLabel('Objectives').fill('Reach the ford');
  await page.getByText('Save journal').click();
  await peer.getByText('Party journal',{exact:true}).click();
  await expect(peer.getByLabel('Objectives')).toHaveValue('Reach the ford');
});

test('a PIN unlock stays with the player through detail, edit and reload', { tag: '@p0' }, async ({page,context}) => {
  await join(page, 'vault');
  const other = await context.newPage();
  await other.goto(page.url());
  await connected(other);
  await page.getByLabel('Character PIN').fill('3489');
  await page.getByText('Claim', {exact:true}).click();
  await expect(page.getByText('HP & combat')).toBeVisible();
  await expect(other.getByText('Unlock')).toBeVisible();
  await expect(other.getByText('HP & combat')).toHaveCount(0);
  await page.locator('.character-card img').click();
  await connected(page);
  await page.getByText('5 Damage').click();
  await expect(other.locator('.hp')).toHaveText('7 / 12');
  await page.reload();
  await connected(page);
  await page.locator('.char-header summary').click();
  await page.getByText('Edit Character').click();
  await connected(page);
  await page.getByLabel('Name',{exact:true}).fill('Fox');
  await page.getByText('Save Changes').click();
  await expect(other.locator('.character-card b')).toHaveText('Fox');
});

test('portraits, notes, counters, export, recovery and import', { tag: '@p1' }, async ({page}) => {
  await join(page, 'portraits');
  await page.locator('.session-header summary').click();
  await page.getByText('Create Character').click();
  await connected(page);
  await page.getByAltText('Ranger').click();
  await expect(page.getByLabel('Picture URL')).toHaveValue('/images/ranger.svg');
  await page.getByLabel('Upload portrait').setInputFiles({
    name: 'avatar.png', mimeType:'image/png', buffer: await page.getByAltText('Ranger').screenshot()
  });
  await expect(page.getByLabel('Picture URL')).toHaveValue(/^data:image\/jpeg/);
  for (const [label,value] of Object.entries({
    Name:'River',Class:'Bard',Heritage:'Elf',Level:'2','Max HP':'10','Armor Class (AC)':'14','Class Save DC (CDC)':'13'
  })) await page.getByLabel(label,{exact:true}).fill(value);
  await page.getByRole('button',{name:'Create Character'}).click();
  await expect(page.getByRole('heading',{name:'River'})).toBeVisible();
  await connected(page);
  await page.getByLabel('Character notes').fill('A secret');
  await page.getByText('Save notes').click();
  await page.getByLabel('Resource name or spell level').fill('Ki');
  await page.getByLabel('Maximum').fill('4');
  await page.getByText('Add counter').click();
  await expect(page.getByText('Ki · 4 / 4')).toBeVisible();
  await page.locator('.char-header summary').click();
  const promise = page.waitForEvent('download');
  await page.getByText('Export JSON').click();
  const file = await (await promise).path();
  await page.getByRole('link',{name:'Delete Character'}).click();
  await page.getByRole('button',{name:'Delete Character'}).click();
  await page.getByText(/Recycle bin/).click();
  await page.getByText('Restore',{exact:true}).click();
  await expect(page.locator('.character-card')).toHaveCount(1);
  await page.getByText('Import character').click();
  await page.getByLabel('Character JSON').setInputFiles({name:'hero.json',mimeType:'application/json',buffer:require('node:fs').readFileSync(file)});
  await page.getByText('Import JSON').click();
  await expect(page.locator('.character-card')).toHaveCount(2);
  await page.locator('.character-card img').last().click();
  await expect(page.getByLabel('Character notes')).toHaveValue('A secret');
});

test('a GM can copy a roster, archive it and restore it from the session list', { tag: '@p1' }, async ({page}) => {
  await page.goto('/users/log_in');
  await connected(page);
  await page.getByLabel('Email').fill('gm@example.test');
  await page.getByLabel('Password',{exact:true}).fill('test-only-password');
  await page.getByRole('button',{name:'Sign in'}).click();
  await expect(page).toHaveURL('/');
  await join(page,'source');
  await page.getByText('GM settings').click();
  await page.getByLabel('New alias').fill('replica');
  await page.getByText('Duplicate session').click();
  await expect(page.getByRole('heading',{name:'source (copy)'})).toBeVisible();
  await connected(page);
  await expect(page.locator('.character-card')).toContainText('Pip');
  await page.getByText('GM settings').click();
  await page.getByLabel('Access',{exact:true}).selectOption('spectator');
  await page.getByText('Save access').click();
  await expect(page.locator('strong').filter({hasText:'Spectator'})).toBeVisible();
  await page.getByText('Archive session',{exact:true}).click();
  await expect(page.getByText('Archived · read only')).toBeVisible();
  await expect(page.getByText('HP & combat')).toHaveCount(0);
  await page.goto('/party-tracker/session/all');
  await connected(page);
  await expect(page.locator('#sessions')).not.toContainText('source (copy)');
  await page.getByText('Archived sessions').click();
  await page.getByRole('link',{name:'source (copy)'}).click();
  await connected(page);
  await page.getByText('GM settings').click();
  await page.getByText('Restore session').click();
  await expect(page.getByText('HP & combat')).toBeVisible();
  await page.goto('/party-tracker');
  await expect(page.locator('#recent-session a')).toHaveCount(2);
});
