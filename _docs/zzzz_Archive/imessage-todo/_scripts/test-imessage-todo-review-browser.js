// Run with playwright-cli run-code --filename against the synthetic fixture on 18767.
async page => {
  const started = Date.now();
  const assert = (value, message) => { if (!value) throw new Error(message); };
  let editHook = null, readHook = null;
  const edits = [];
  await page.unroute('https://inbox.fixture.test/**');
  await page.route('https://inbox.fixture.test/**', async route => {
    const req = route.request();
    const editing = req.method() === 'POST' && req.url().endsWith('/edit');
    const reading = req.method() === 'GET' && req.url().includes('/api/items');
    const hook = editing ? editHook : reading ? readHook : null;
    if (editing) { edits.push(JSON.parse(req.postData())); editHook = null; }
    if (reading) readHook = null;
    const response = await route.fetch({url:req.url().replace('https://inbox.fixture.test','http://127.0.0.1:18767'),
      headers:{...req.headers(),host:'inbox.fixture.test','tailscale-user-login':'owner@fixture.test'}});
    if (hook) await hook(route, response); else await route.fulfill({response});
  });
  await page.goto('https://inbox.fixture.test/');
  await page.getByText('Connected',{exact:true}).waitFor();
  // All setup uses the public API and the disposable fixture database.
  const ids = await page.evaluate(async () => {
    const config = await (await fetch('/api/config')).json();
    const post = async (url, body) => {
      const response = await fetch(url,{method:'POST',headers:{'Content-Type':'application/json','X-CSRF-Token':config.csrf_token},body:JSON.stringify(body)});
      if (!response.ok) throw new Error(await response.text());
      return response.json();
    };
    for (const item of (await (await fetch('/api/items?state=active')).json()).items)
      await post('/api/items/'+item.id+'/edit',{revision:item.revision,changes:{state:'archived'}});
    const ids = [];
    for (let index=1;index<=12;index++) {
      const item = await post('/api/items',{request_id:crypto.randomUUID(),title:'Review reference '+String(index).padStart(2,'0'),
        notes:'A saved note that stays local. Useful context for a later decision.',workflow:'inbox',labels:['fixture'],
        urls:['https://example.test/reference/'+index,'https://second.test/reading/'+index]});
      ids.push(item.id);
    }
    return ids;
  });
  const dialog = page.locator('#review-dialog');
  const current = () => page.locator('.review-item').getAttribute('data-item-id');
  const waitItem = id => page.waitForFunction(id => document.querySelector('.review-item')?.dataset.itemId === id,id);
  const action = name => dialog.getByRole('button',{name,exact:true}).click();
  const apiEdit = (id,changes) => page.evaluate(async ({id,changes}) => {
    const config = await (await fetch('/api/config')).json();
    const item = await (await fetch('/api/items/'+id)).json();
    const response = await fetch('/api/items/'+id+'/edit',{method:'POST',headers:{'Content-Type':'application/json','X-CSRF-Token':config.csrf_token},body:JSON.stringify({revision:item.revision,changes})});
    if (!response.ok) throw new Error(await response.text());
    return response.json();
  },{id,changes});
  await page.reload();
  await page.getByText('Connected',{exact:true}).waitFor();
  await page.getByRole('searchbox',{name:'Search',exact:true}).fill('Does not match');
  await page.getByRole('button',{name:'Review 10',exact:true}).click();
  await waitItem(ids[0]);
  assert((await page.locator('#review-progress').textContent()).includes('0 of 10'),'Review must ignore list filters and cap at ten');
  assert(await dialog.locator('a').count() === 2,'All saved links must appear');
  assert(await dialog.locator('img,iframe').count() === 0,'Cards must not load remote media');
  await page.setViewportSize({width:1365,height:900});
  await page.screenshot({path:'output/playwright/inbox-review-desktop.png',fullPage:true});
  await page.setViewportSize({width:390,height:844});
  assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth),'Phone layout overflows');
  await page.screenshot({path:'output/playwright/inbox-review-mobile.png',fullPage:true});
  // Receipt delayed after commit: navigation may continue; late completion owns only its item.
  let release;
  const gate = new Promise(resolve => {release=resolve;});
  editHook = async (route,response) => {await gate; await route.fulfill({response});};
  await action('Explore');
  assert(await current() === ids[0],'Advanced before receipt');
  assert(await dialog.getByRole('button',{name:'Implement',exact:true}).isDisabled(),'Duplicate item actions enabled');
  await action('Next'); await waitItem(ids[1]); release();
  await page.waitForFunction(() => document.querySelector('#review-progress').textContent.includes('1 saved'));
  assert(await current() === ids[1],'Late receipt hijacked navigation');
  // An old detail read may arrive after a newer confirmed classification.
  await page.evaluate(id => loadItem(id,false),ids[1]);
  let releaseRead, readReady;
  const readGate = new Promise(resolve => {releaseRead=resolve;});
  const readStarted = new Promise(resolve => {readReady=resolve;});
  readHook = async (route,response) => {readReady(); await readGate; await route.fulfill({response});};
  await page.evaluate(id => {window.fixtureDetailRead = loadItem(id,false);}, ids[1]);
  await readStarted;
  // Lost response after durable commit: frozen request UUID/revision/body retries exactly once.
  editHook = async route => route.abort('failed');
  await action('Implement');
  await dialog.getByRole('button',{name:'Retry save',exact:true}).waitFor();
  assert(await current() === ids[1],'Unconfirmed save advanced');
  const lost = edits.at(-1);
  await action('Retry save'); await waitItem(ids[2]);
  releaseRead();
  await page.evaluate(() => window.fixtureDetailRead);
  assert(await page.locator('#edit-workflow').inputValue() === 'implement','Stale detail reverted the confirmed classification');
  assert(!await page.locator('#review-start').isDisabled(),'Late detail left the editor busy');
  assert(JSON.stringify(edits.at(-1)) === JSON.stringify(lost),'Retry changed the submitted request');
  const saved = await page.evaluate(async id => (await fetch('/api/items/'+id)).json(),ids[1]);
  assert(saved.revision === lost.revision+1,'Retry applied the edit twice');
  // Another device changes notes. A stale classification must fail and retain its place.
  await apiEdit(ids[2],{notes:'Newer note from a second device'});
  await action('Explore');
  await dialog.getByRole('button',{name:'Reload item',exact:true}).waitFor();
  assert(await current() === ids[2],'Conflict advanced selection');
  await action('Reload item');
  await page.getByText('Latest saved item loaded. Review it before choosing again.',{exact:true}).waitFor();
  await action('Explore'); await waitItem(ids[3]);
  const preserved = await page.evaluate(async id => (await fetch('/api/items/'+id)).json(),ids[2]);
  assert(preserved.notes === 'Newer note from a second device' && preserved.labels[0] === 'fixture','Classification overwrote other fields');
  // Undo uses the saved revision, even if a newer device revision exists.
  await apiEdit(ids[2],{notes:'Even newer note'});
  await page.locator('#review-undo').click();
  await page.waitForFunction(() => document.querySelector('#review-undo').disabled);
  const conflict = await page.evaluate(async id => (await fetch('/api/items/'+id)).json(),ids[2]);
  assert(conflict.workflow === 'explore' && conflict.notes === 'Even newer note','Undo overwrote another device edit');
  assert(await current() === ids[3],'Undo rewound selection');
  // An old Undo receipt must not consume a newer item's Undo or steal selection.
  await action('Explore'); await waitItem(ids[4]);
  let releaseUndo;
  const undoGate = new Promise(resolve => {releaseUndo=resolve;});
  editHook = async (route,response) => {await undoGate; await route.fulfill({response});};
  await page.locator('#review-undo').click();
  await action('Implement'); await waitItem(ids[5]);
  releaseUndo();
  await page.waitForFunction(() => document.querySelector('#review-status').textContent.startsWith('Previous classification restored'));
  assert((await page.locator('#review-undo').textContent()).includes('Review reference 05'),'Old Undo consumed newer Undo');
  assert(await current() === ids[5],'Old Undo stole position');
  await page.locator('#review-undo').click();
  await page.waitForFunction(() => !document.querySelector('#review-undo'));
  const restored = await page.evaluate(async id => (await fetch('/api/items/'+id)).json(),ids[4]);
  assert(restored.workflow === 'inbox','Undo did not restore workflow');
  // Modifier shortcut is ignored; keyboard Skip changes no saved data.
  const beforeSkip = edits.length;
  await page.keyboard.press('Control+e');
  assert(await current() === ids[5] && edits.length === beforeSkip,'Modifier shortcut triggered an action');
  await page.keyboard.press('s'); await waitItem(ids[6]);
  for (let index=6;index<10;index++) await action('Skip');
  await dialog.getByRole('heading',{name:'End of this queue',exact:true}).waitFor();
  assert(edits.length === beforeSkip,'Skip sent a mutation');
  await action('Return to remaining items'); await waitItem(ids[3]);
  await action('Skip'); await action('Skip');
  // Navigate to end after revisiting the restored items. No wrap or automatic refill.
  for (let index=5;index<10;index++) await action('Skip');
  await dialog.getByRole('heading',{name:'Review complete',exact:true}).waitFor();
  assert((await page.locator('#review-progress').textContent()).includes('10 of 10'),'Finite session did not complete');
  assert(await dialog.locator('.review-item').count() === 0,'Session refilled automatically');
  assert(await page.evaluate(() => localStorage.length === 0 && sessionStorage.length === 0),'Browser wrote persistent storage');
  return {passed:true,elapsed_ms:Date.now()-started,scenarios:12,queue_size:10};
}
