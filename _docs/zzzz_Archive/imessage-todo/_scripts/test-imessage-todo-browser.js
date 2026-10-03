// Run with playwright-cli run-code --filename; uses only the synthetic fixture server.
async page => {
  const started = Date.now();
  const assert = (value, message) => { if (!value) throw new Error(message); };
  const captures = [];
  let dropCaptureResponse = true, capturedId = null, delayDetail = false;
  await page.unroute('https://inbox.fixture.test/**');
  await page.route('https://inbox.fixture.test/**', async route => {
    const incoming = route.request();
    const url = incoming.url();
    if (delayDetail && incoming.method() === 'GET' && /\/api\/items\/[^/?]+$/.test(url)) {
      await page.waitForTimeout(350);
    }
    const response = await route.fetch({
      url: url.replace('https://inbox.fixture.test', 'http://127.0.0.1:18766'),
      headers: {...incoming.headers(), host: 'inbox.fixture.test', 'tailscale-user-login': 'owner@fixture.test'},
    });
    if (incoming.method() === 'POST' && url.endsWith('/api/items')) {
      captures.push(JSON.parse(incoming.postData()));
      const item = await response.json();
      capturedId = item.id;
      if (dropCaptureResponse) { dropCaptureResponse = false; await route.abort('failed'); return; }
    }
    await route.fulfill({response});
  });
  await page.setViewportSize({width: 1365, height: 900});
  await page.goto('https://inbox.fixture.test/');
  await page.getByText('Connected', {exact: true}).waitFor();
  assert(await page.locator('#items img').count() === 0, 'Hostile title must remain plain text');
  await page.getByRole('button', {name: 'Add item', exact: true}).click();
  await page.getByLabel('Title', {exact: true}).fill('Browser fixture task');
  await page.getByLabel('Notes', {exact: true}).fill('Original approved draft');
  await page.locator('#edit-workflow').selectOption('explore');
  await page.getByLabel('Labels (comma separated)').fill('fixture, phone');
  await page.getByLabel('HTTP(S) links (one per line)').fill('https://example.test/reference');
  await page.getByRole('button', {name: 'Save item', exact: true}).click();
  await page.getByText(/Save failed; your draft remains here/).waitFor();
  await page.getByLabel('Notes', {exact: true}).fill('Newer draft after lost receipt');
  await page.getByRole('button', {name: 'Save item', exact: true}).click();
  await page.getByText(/Original capture saved/).waitFor();
  assert(captures.length === 2 && captures[0].request_id === captures[1].request_id, 'Capture retry must reuse request identity');
  assert(captures[0].notes === captures[1].notes, 'Uncertain capture retry must retain exact submitted content');
  assert(await page.getByLabel('Notes', {exact: true}).inputValue() === 'Newer draft after lost receipt', 'Newer draft must survive old capture receipt');
  await page.getByRole('button', {name: 'Save changes', exact: true}).click();
  await page.getByText(/^Saved · /).waitFor();
  // Edit the same server revision independently, then submit a stale browser revision.
  await page.evaluate(async id => {
    const config = await (await fetch('/api/config')).json();
    const item = await (await fetch('/api/items/' + id)).json();
    await fetch('/api/items/' + id + '/edit', {method:'POST', headers:{'Content-Type':'application/json','X-CSRF-Token':config.csrf_token}, body:JSON.stringify({revision:item.revision,changes:{notes:'Changed on second device'}})});
  }, capturedId);
  await page.getByLabel('Notes', {exact: true}).fill('Stale draft retained');
  await page.getByRole('button', {name: 'Save changes', exact: true}).click();
  await page.getByText(/Item changed; reload before saving/).waitFor();
  assert(await page.getByLabel('Notes', {exact: true}).inputValue() === 'Stale draft retained', 'Stale edit was lost');
  page.once('dialog', dialog => dialog.accept());
  await page.getByRole('button', {name:'Reload saved item',exact:true}).click();
  await page.waitForFunction(() => document.getElementById('edit-notes').value === 'Changed on second device');
  // During a delayed detail selection, the previous editor is frozen.
  delayDetail = true;
  await page.getByRole('button').filter({hasText:'Read a synthetic reference'}).click();
  assert(await page.getByLabel('Notes', {exact:true}).isDisabled(), 'Editor must freeze while selection loads');
  await page.waitForFunction(() => document.getElementById('edit-notes').value === 'Approved fixture notes');
  delayDetail = false;
  await page.screenshot({path:'output/playwright/inbox-desktop.png',fullPage:true});
  // Phone list/detail and lifecycle flows.
  await page.setViewportSize({width:390,height:844});
  await page.getByRole('button',{name:'← Back to list',exact:true}).click();
  assert(!await page.getByRole('region',{name:'Item detail',exact:true}).isVisible(), 'Phone back must show list');
  await page.getByRole('button').filter({hasText:'Browser fixture task'}).click();
  await page.getByRole('button',{name:'Complete',exact:true}).click();
  await page.getByText(/^Saved · /).waitFor();
  await page.getByRole('button',{name:'← Back to list',exact:true}).click();
  await page.getByRole('combobox',{name:'State',exact:true}).selectOption('done');
  await page.getByRole('button').filter({hasText:'Browser fixture task'}).click();
  await page.getByRole('button',{name:'Reopen',exact:true}).click();
  await page.getByText(/^Saved · /).waitFor();
  await page.getByRole('button',{name:'Archive',exact:true}).click();
  await page.getByText(/^Saved · /).waitFor();
  await page.getByRole('button',{name:'← Back to list',exact:true}).click();
  await page.getByRole('combobox',{name:'State',exact:true}).selectOption('archived');
  await page.getByRole('searchbox',{name:'Search',exact:true}).fill('Browser fixture');
  await page.getByRole('button').filter({hasText:'Browser fixture task'}).click();
  await page.getByRole('button',{name:'Reopen',exact:true}).click();
  await page.getByText(/^Saved · /).waitFor();
  assert(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), 'Phone page overflows horizontally');
  await page.screenshot({path:'output/playwright/inbox-mobile.png',fullPage:true});
  // Exact repository draft change resets confirmation; durable receipt survives reload.
  await page.getByRole('button',{name:'Promote',exact:true}).click();
  await page.locator('#confirm-publish').check();
  await page.locator('#preview-repository').selectOption('fixture/other');
  await page.getByText('Repository: fixture/other',{exact:true}).waitFor();
  assert(!await page.locator('#confirm-publish').isChecked(), 'Changed repository must reset approval');
  await page.locator('#confirm-publish').check();
  await page.getByRole('button',{name:'Publish',exact:true}).click();
  await page.getByText('Status: succeeded',{exact:true}).waitFor();
  await page.getByRole('button',{name:'Cancel',exact:true}).click();
  await page.reload();
  await page.getByRole('combobox',{name:'State',exact:true}).selectOption('promoted');
  await page.getByRole('button').filter({hasText:'Browser fixture task'}).click();
  await page.getByRole('button',{name:'View promotion',exact:true}).click();
  await page.getByText('Status: succeeded',{exact:true}).waitFor();
  assert(await page.locator('#delivery-status a').getAttribute('href') === 'https://github.com/fixture/other/issues/1', 'Durable external receipt missing after reload');
  await page.getByRole('button',{name:'Cancel',exact:true}).click();
  // Synthetic remote create commits but raises timeout, then a fresh page reconciles it.
  await page.getByRole('button',{name:'Add item',exact:true}).click();
  await page.getByLabel('Title',{exact:true}).fill('Ambiguous browser fixture');
  await page.getByRole('button',{name:'Save item',exact:true}).click();
  await page.getByText(/^Saved · /).waitFor();
  await page.getByRole('button',{name:'Promote',exact:true}).click();
  await page.locator('#confirm-publish').check();
  await page.getByRole('button',{name:'Publish',exact:true}).click();
  await page.getByText(/Status: needs-reconciliation/).waitFor();
  await page.getByRole('button',{name:'Cancel',exact:true}).click();
  await page.reload();
  await page.getByRole('button').filter({hasText:'Ambiguous browser fixture'}).click();
  await page.getByRole('button',{name:'View promotion',exact:true}).click();
  await page.getByText(/Status: needs-reconciliation/).waitFor();
  await page.locator('#confirm-publish').check();
  await page.getByRole('button',{name:'Retry promotion',exact:true}).click();
  await page.getByText('Status: succeeded',{exact:true}).waitFor();
  assert(await page.evaluate(() => localStorage.length === 0 && sessionStorage.length === 0), 'App wrote browser persistent storage');
  const result = {passed:true,elapsed_ms:Date.now()-started,capture_retry_requests:2,desktop:'1365x900',mobile:'390x844'};
  await page.evaluate(value => { window.__inboxSmokeResult = value; }, result);
  return result;
}
