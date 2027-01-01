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

test('a PIN unlock stays with the player through detail, edit and reload', { tag: '@p0' }, async ({page,context,observer}) => {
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

  await observer.goto(new URL('/users/log_in', page.url()).href);
  await connected(observer);
  await observer.getByLabel('Email').fill('gm@example.test');
  await observer.getByLabel('Password', { exact: true }).fill('test-only-password');
  await observer.getByRole('button', { name: 'Sign in' }).click();
  await expect(observer).toHaveURL(new URL('/', page.url()).href);
  await observer.goto(other.url());
  await connected(observer);
  await observer.getByText('Clear PIN').click();
  await expect(page.getByText('Claim', {exact:true})).toBeVisible();
  await expect(page.getByText('5 Damage')).toHaveCount(0);
  await expect(other.getByText('Claim', {exact:true})).toBeVisible();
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
  await expect(page.getByAltText('Selected portrait')).toHaveAttribute('src', /^data:image\/jpeg/);
  await expect(page.getByLabel('Picture URL')).toHaveValue('');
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
  const source = page.url();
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
  // A character change on another tab refreshes the index while the GM is browsing it.
  const editor = await page.context().newPage();
  await editor.goto(source);
  await connected(editor);
  await editor.locator('.character-card summary').click();
  await editor.getByRole('link', {name: 'Edit Character'}).click();
  await connected(editor);
  await editor.getByLabel('Name', {exact: true}).fill('Rowan');
  await editor.getByRole('button', {name: 'Save Changes'}).click();
  await expect(page.locator('#characters')).toContainText('Rowan');
  await expect(page.getByRole('link',{name:'source (copy)'})).toBeVisible();
  await page.getByRole('link',{name:'source (copy)'}).click();
  await connected(page);
  await page.getByText('GM settings').click();
  await page.getByText('Restore session').click();
  await expect(page.getByText('HP & combat')).toBeVisible();
  await page.goto('/party-tracker');
  await expect(page.locator('#recent-session a')).toHaveCount(2);
});

test('character details and roster follow edits and combat over live connections', { tag: '@p0' }, async ({page, context, observer: peer}) => {
  await join(page, 'sync');
  const roster = await context.newPage();
  await roster.goto(page.url());
  await connected(roster);
  await page.locator('.character-card img').click();
  await connected(page);
  await peer.goto(page.url());
  await connected(peer);
  const navigations = [];
  for (const watcher of [peer, roster]) {
    watcher.on('framenavigated', frame => navigations.push(frame.url()));
  }

  await page.locator('.char-header summary').click();
  await page.getByText('Edit Character').click();
  await connected(page);
  for (const [label, value] of Object.entries({
    Name: 'Sage', Class: 'Wizard', Heritage: 'Dwarf', Level: '5',
    'Max HP': '19', 'Armor Class (AC)': '16', 'Class Save DC (CDC)': '14',
  })) await page.getByLabel(label, { exact: true }).fill(value);
  await page.getByAltText('Wizard', { exact: true }).click();
  await page.getByText('Save Changes').click();
  await expect(page.locator('.char-header h2')).toHaveText('Sage');
  await connected(page);
  for (const watcher of [peer, roster]) {
    await expect(watcher.locator('.portrait')).toHaveAttribute('src', '/images/wizard.svg');
    await expect(watcher.locator('.portrait')).toHaveAttribute('alt', 'Sage');
    await expect(watcher.getByText('Level 5 Dwarf Wizard · AC 16 · Class DC 14')).toBeVisible();
    await expect(watcher.locator('.hp')).toHaveText('12 / 19');
  }

  await page.getByLabel('Background').fill('Scholar');
  await page.getByLabel('Character notes').fill('Find the library');
  await page.getByText('Save notes').click();
  await expect(peer.getByLabel('Background')).toHaveValue('Scholar');
  await expect(peer.getByLabel('Character notes')).toHaveValue('Find the library');
  for (const [type, name, label] of [['resource', 'Luck', 'Luck'], ['spell', '2', 'Spell slots L2']]) {
    await page.getByLabel('Counter type').selectOption(type);
    await page.getByLabel('Resource name or spell level').fill(name);
    await page.getByLabel('Maximum').fill('3');
    await page.getByText('Add counter').click();
    await expect(peer.getByText(label + ' · 3 / 3')).toBeVisible();
    await page.locator('button[phx-value-name="' + label + '"][phx-value-by="-1"]').click();
    await expect(peer.getByText(label + ' · 2 / 3')).toBeVisible();
  }
  // An unrelated character update must not clear drafts between typing and submitting.
  await page.getByLabel('HP amount').fill('4');
  await page.getByLabel('HP action').selectOption('temporary');
  await page.getByLabel('Condition', {exact: true}).fill('Poisoned');
  await page.getByLabel('Condition', {exact: true}).blur();
  await page.getByLabel('Initiative', {exact: true}).fill('17');
  await page.getByText('Set initiative').click();
  await expect(page.getByText('Initiative 17', {exact: true})).toBeVisible();
  await expect(page.getByLabel('Condition', {exact: true})).toHaveValue('Poisoned');
  await page.getByText('Toggle condition').click();
  await expect(page.getByLabel('HP amount')).toHaveValue('4');
  await expect(page.getByLabel('HP action')).toHaveValue('temporary');
  await page.getByText('Apply').click();
  for (const watcher of [peer, roster]) {
    await expect(watcher.getByText('Initiative 17', {exact: true})).toBeVisible();
    await expect(watcher.getByText('Poisoned', {exact: true})).toBeVisible();
    await expect(watcher.getByText('+4 temporary HP')).toBeVisible();
  }
  await page.getByLabel('HP amount').fill('16');
  await page.getByLabel('HP action').selectOption('damage');
  await page.getByText('Apply').click();
  await expect(peer.locator('.hp')).toHaveText('0 / 19');
  await page.getByText('Success', {exact: true}).click();
  await page.getByText('Failure', {exact: true}).click();
  for (const watcher of [peer, roster]) {
    await expect(watcher.getByText(/1 successes · 1 failures/)).toBeVisible();
  }
  await page.getByText('Undo last HP change').click();
  await expect(peer.locator('.hp')).toHaveText('12 / 19');
  await expect(peer.getByText(/Death saves/)).toHaveCount(0);
  expect(navigations).toEqual([]);

  await page.locator('.char-header summary').click();
  await page.getByRole('link', {name:'Delete Character'}).click();
  await page.getByRole('button', {name:'Delete Character'}).click();
  await expect(peer).toHaveURL(roster.url());
  await connected(peer);
  await expect(roster.locator('.character-card')).toHaveCount(0);
  await roster.getByText(/Recycle bin/).click();
  await roster.getByText('Restore', {exact:true}).click();
  await expect(peer.locator('.character-card b')).toHaveText('Sage');
});


test('players upload and replace portraits without a URL, including by drop', { tag: '@p1' }, async ({page, observer}) => {
  await join(page, 'photos');
  await observer.goto(page.url());
  await connected(observer);
  await page.locator('.session-header summary').click();
  await page.getByText('Create Character').click();
  await connected(page);
  const picker = page.getByLabel('Upload portrait');
  const preview = page.getByAltText('Selected portrait');
  await picker.setInputFiles({name: 'bad.png', mimeType: 'image/png', buffer: Buffer.from('broken')});
  await expect(page.getByText(/Could not read the image/)).toBeVisible();
  await picker.setInputFiles({
    name: 'portrait.png', mimeType: 'image/png', buffer: await page.getByAltText('Knight').screenshot(),
  });
  await expect(preview).toHaveAttribute('src', /^data:image\/jpeg/);
  const first = await preview.getAttribute('src');
  for (const [label, value] of Object.entries({
    Name: 'Ivy', Class: 'Bard', Heritage: 'Elf', Level: '2', 'Max HP': '12',
    'Armor Class (AC)': '14', 'Class Save DC (CDC)': '13',
  })) await page.getByLabel(label, {exact: true}).fill(value);
  await page.getByRole('button', {name:'Create Character'}).click();
  await expect(observer.locator('.portrait')).toHaveAttribute('src', first);
  await expect(page.locator('.portrait')).toHaveAttribute('src', first);
  await page.locator('.char-header summary').click();
  await page.getByText('Edit Character').click();
  await connected(page);
  await expect(page.getByLabel('Picture URL')).toHaveValue('');
  await expect(preview).toHaveAttribute('src', first);
  const transfer = await page.evaluateHandle(async () => {
    const canvas = document.createElement('canvas');
    canvas.width = 800;
    canvas.height = 400;
    const blob = await new Promise(resolve => canvas.toBlob(resolve, 'image/webp'));
    const data = new DataTransfer();
    data.items.add(new File([blob], 'new.webp', {type: blob.type}));
    return data;
  });
  await page.locator('.portrait-upload').dispatchEvent('drop', {dataTransfer: transfer});
  await expect(preview).not.toHaveAttribute('src', first);
  await expect(preview).toHaveJSProperty('naturalWidth', 256);
  await expect(preview).toHaveJSProperty('naturalHeight', 128);
  const replacement = await preview.getAttribute('src');
  await page.getByText('Save Changes').click();
  await expect(observer.locator('.portrait')).toHaveAttribute('src', replacement);
  await expect(page.locator('.portrait')).toHaveAttribute('src', replacement);
  await page.reload();
  await expect(page.locator('.portrait')).toHaveAttribute('src', replacement);
});

test('tracker uses the device theme until the player chooses a mode', { tag: '@p2' }, async ({ page }) => {
  await page.emulateMedia({ colorScheme: 'dark' });
  await page.setViewportSize({ width: 375, height: 812 });
  await page.goto('/party-tracker');
  await connected(page);
  const toggle = page.getByRole('button', { name: 'Dark mode' });
  const root = page.locator('html');
  await expect(toggle).toHaveAttribute('aria-pressed', 'true');
  await expect(toggle.locator('.hero-sun')).toBeVisible();
  await expect(root).toHaveCSS('color-scheme', 'dark');
  await page.getByLabel('Session Alias').fill('battle');
  await toggle.click();
  await expect(toggle.locator('.hero-moon')).toBeVisible();
  await page.getByRole('button', { name: 'Join Session' }).click();
  await expect(page.locator('.character-card')).toBeVisible();
  await expect(root).toHaveCSS('color-scheme', 'light');
  await toggle.press('Enter');
  await page.emulateMedia({ colorScheme: 'light' });
  await page.reload();
  await connected(page);
  await expect(root).toHaveCSS('color-scheme', 'dark');
  await expect(page.locator('.hp')).toHaveCSS('color', 'rgb(255, 255, 255)');
});
