// Run with playwright-cli run-code --filename; disposable fixture on port 18768.
async page => {
  const started = Date.now();
  const assert = (value, message) => { if (!value) throw new Error(message); };
  let readHook = null, editHook = null, restored = null;
  const reads = [], writes = [];
  await page.unroute('https://inbox.fixture.test/**');
  await page.route('https://inbox.fixture.test/**', async route => {
    const req = route.request(), url = {pathname:req.url().replace('https://inbox.fixture.test','').split('?')[0]};
    const reading = req.method() === 'GET' && url.pathname.startsWith('/api/');
    const writing = req.method() === 'POST';
    if (reading) reads.push({path:url.pathname, time:Date.now()});
    if (writing) writes.push({path:url.pathname, body:JSON.parse(req.postData())});
    const hook = reading && readHook?.matches(url) ? readHook : writing && editHook?.matches(url) ? editHook : null;
    if (hook === readHook) readHook = null;
    if (hook === editHook) editHook = null;
    const response = await route.fetch({url:req.url().replace('https://inbox.fixture.test','http://127.0.0.1:18768'),
      headers:{...req.headers(),host:'inbox.fixture.test','tailscale-user-login':'owner@fixture.test'}});
    if (hook) return hook.run(route,response);
    // Model an operator-restored response, including lower revisions. The fixture
    // still exercises the real HTTP app; this recovery case injects response data.
    if (restored && reading && url.pathname.startsWith('/api/items')) {
      const data = await response.json();
      if (Array.isArray(data.items)) data.items = data.items.map(item => item.id === restored.id ? restored : item);
      else if (data.id === restored.id) Object.assign(data,restored);
      return route.fulfill({response,json:data});
    }
    await route.fulfill({response});
  });
  await page.setViewportSize({width:1365,height:900});
  await page.goto('https://inbox.fixture.test/');
  await page.getByText('Connected',{exact:true}).waitFor();
  const idle = () => page.waitForFunction(() => !state.refreshRunning && !state.requests && !state.busy);
  const visibility = hidden => page.evaluate(hidden => {
    Object.defineProperty(document,'hidden',{configurable:true,get:()=>hidden});
    document.dispatchEvent(new Event('visibilitychange'));
  },hidden);
  const foreground = async () => {
    await visibility(true); await visibility(false);
    await page.waitForFunction(() => !state.refreshWanted && !state.refreshRunning && !state.requests);
  };
  const api = (path,body) => page.evaluate(async ({path,body}) => {
    const config = await (await fetch('/api/config')).json();
    const response = await fetch(path,{method:body ? 'POST':'GET',headers:body ? {'Content-Type':'application/json','X-CSRF-Token':config.csrf_token}:{},body:body ? JSON.stringify(body):undefined});
    if (!response.ok) throw new Error(await response.text());
    return response.json();
  },{path,body});
  const edit = async (id,changes) => { const item=await api('/api/items/'+id); return api('/api/items/'+id+'/edit',{revision:item.revision,changes}); };
  for (const item of (await api('/api/items?state=active')).items) await edit(item.id,{state:'archived'});
  const first = await api('/api/items',{request_id:await page.evaluate(()=>crypto.randomUUID()),title:'Refresh fixture A',notes:'Original note',workflow:'inbox',labels:[],urls:[]});
  const second = await api('/api/items',{request_id:await page.evaluate(()=>crypto.randomUUID()),title:'Refresh fixture B',notes:'Second note',workflow:'inbox',labels:[],urls:[]});
  await foreground();
  await page.getByRole('button').filter({hasText:'Refresh fixture A'}).click();
  await idle();
  await edit(first.id,{title:'Refresh fixture A external',notes:'External note'});
  // The ordinary five-second timer propagates another client's edit.
  await page.waitForFunction(() => document.querySelector('#edit-notes')?.value === 'External note',null,{timeout:8000});
  assert(await page.locator('#items').textContent().then(s=>s.includes('Refresh fixture A external')),'Automatic list refresh missed external edit');
  // A clean focused editor is stable, including selection; blur makes it refreshable.
  await page.locator('#edit-notes').focus();
  await page.locator('#edit-notes').evaluate(el=>el.setSelectionRange(2,6));
  await edit(first.id,{notes:'Focused external change'});
  await foreground();
  assert(await page.locator('#edit-notes').inputValue() === 'External note','Polling replaced focused editor');
  assert(await page.locator('#edit-notes').evaluate(el=>document.activeElement===el && el.selectionStart===2 && el.selectionEnd===6),'Focused selection was lost');
  await page.locator('#search').focus(); await foreground();
  assert(await page.locator('#edit-notes').inputValue() === 'Focused external change','Clean detail did not refresh after blur');
  await page.locator('#edit-notes').fill('My unsaved note');
  await edit(first.id,{notes:'Another external note'});
  await page.locator('#search').focus(); await foreground();
  assert(await page.locator('#edit-notes').inputValue() === 'My unsaved note','Dirty draft was discarded');
  await page.getByRole('button',{name:'Save changes',exact:true}).click();
  await page.getByText(/Item changed; reload before saving/).waitFor();
  await page.evaluate(id=>loadItem(id,false),first.id); await idle();
  // Preserve the same list button node and keyboard focus across refresh.
  const row=page.locator(`#items li[data-item-id="${first.id}"] button`);
  await row.focus(); await foreground();
  assert(await row.evaluate(el=>document.activeElement===el),'List refresh lost keyboard focus');
  // No hidden polling, followed by immediate foreground propagation.
  await visibility(true); const hiddenReads=reads.length;
  await page.waitForTimeout(5300);
  assert(reads.length===hiddenReads,'Hidden page continued polling');
  await edit(first.id,{notes:'Foreground change'});
  await visibility(false);
  await page.waitForFunction(() => document.querySelector('#edit-notes')?.value === 'Foreground change',null,{timeout:2000});
  // A slow old lifecycle read stays single-flight and cannot apply after activation.
  let release, ready;
  const gate=new Promise(resolve=>{release=resolve;});
  const reading=new Promise(resolve=>{ready=resolve;});
  readHook={matches:url=>url.pathname==='/api/items',run:async(route,response)=>{
    const data=await response.json(); data.items[0].title='OBSOLETE LIFECYCLE'; ready(); await gate; await route.fulfill({response,json:data});
  }};
  await page.evaluate(()=>{window.obsoleteSeen=false; new MutationObserver(()=>{if(document.querySelector('#items').textContent.includes('OBSOLETE LIFECYCLE')) window.obsoleteSeen=true;}).observe(document.querySelector('#items'),{childList:true,subtree:true});});
  await visibility(true); await visibility(false); await reading;
  await visibility(true); await visibility(false);
  const blockedReads=reads.length;
  await page.waitForTimeout(5300);
  assert(reads.length===blockedReads,'A second poll overlapped a delayed poll');
  release(); await idle(); await foreground();
  assert(!await page.evaluate(()=>window.obsoleteSeen),'Obsolete lifecycle response rendered');
  // Review owns its original revisions and finite queue across external changes.
  await page.getByRole('button',{name:'Review 10',exact:true}).click();
  await page.locator('.review-item').waitFor();
  const reviewBefore=await page.locator('#review-content').textContent();
  const reviewId=await page.locator('.review-item').getAttribute('data-item-id');
  await edit(reviewId,{notes:'Changed outside review'}); await foreground();
  assert(await page.locator('#review-content').textContent()===reviewBefore,'Polling replaced active Review 10 snapshot');
  // An uncertain review edit keeps ownership while the editor is reopened.
  await page.locator('#review-dialog').getByRole('button',{name:'Next',exact:true}).click();
  editHook={matches:url=>url.pathname.endsWith('/edit'),run:route=>route.abort('failed')};
  await page.locator('#review-dialog').getByRole('button',{name:'Explore',exact:true}).click();
  await page.getByRole('button',{name:'Retry save',exact:true}).waitFor();
  const reviewWrite=writes.at(-1);
  await page.getByRole('button',{name:'Close review',exact:true}).click();
  await page.getByRole('button').filter({hasText:'Refresh fixture B'}).click(); await idle();
  const pendingWrites=writes.length;
  await page.getByRole('button',{name:'Save changes',exact:true}).click();
  await page.getByText('Confirm the pending review save before editing this item.',{exact:true}).waitFor();
  await foreground();
  assert(writes.length===pendingWrites,'Editor raced a pending review mutation');
  await page.getByRole('button',{name:'Review 10',exact:true}).click();
  await page.getByRole('button',{name:'Retry save',exact:true}).click();
  await page.waitForFunction(()=>state.review.pending.size===0); await idle();
  assert(JSON.stringify(writes.at(-1))===JSON.stringify(reviewWrite),'Refresh changed uncertain review retry');
  await page.getByRole('button',{name:'Close review',exact:true}).click();
  // Frozen preview and explicit confirmation survive polls; no automatic publication.
  await page.getByRole('button').filter({hasText:'Refresh fixture B'}).click(); await idle();
  await page.getByRole('button',{name:'Promote',exact:true}).click();
  await page.getByText('Repository: fixture/work',{exact:true}).waitFor();
  await page.locator('#confirm-publish').check();
  const preview=await page.locator('#preview').textContent(), writesBefore=writes.length;
  await edit(second.id,{notes:'Changed after preview'}); await foreground();
  assert(await page.locator('#preview').textContent()===preview && await page.locator('#confirm-publish').isChecked(),'Polling altered frozen preview or approval');
  assert(writes.slice(writesBefore).every(write=>write.path.endsWith('/edit')),'Refresh automatically published');
  await page.getByRole('button',{name:'Cancel',exact:true}).click();
  // A lost capture receipt retains its exact UUID/body and any newer draft.
  await page.getByRole('button',{name:'Add item',exact:true}).click();
  await page.locator('#edit-title').fill('Refresh capture'); await page.locator('#edit-notes').fill('Original capture');
  editHook={matches:url=>url.pathname==='/api/items',run:route=>route.abort('failed')};
  await page.getByRole('button',{name:'Save item',exact:true}).click();
  await page.getByText(/Save failed; your draft remains here/).waitFor();
  const lost=writes.at(-1);
  await page.locator('#edit-notes').fill('Newer capture draft'); await page.locator('#search').focus(); await foreground();
  assert(await page.locator('#edit-notes').inputValue()==='Newer capture draft','Uncertain capture draft lost during refresh');
  await page.getByRole('button',{name:'Save item',exact:true}).click();
  await page.getByText(/Original capture saved/).waitFor();
  assert(JSON.stringify(writes.at(-1))===JSON.stringify(lost),'Refresh changed uncertain capture retry');
  assert(await page.locator('#edit-notes').inputValue()==='Newer capture draft','Late receipt discarded newer draft');
  await page.getByRole('button',{name:'Save changes',exact:true}).click(); await idle();
  // A post-receipt authoritative read may lower revision after restore.
  const savedId=await page.evaluate(()=>state.item.id);
  const saved=await api('/api/items/'+savedId);
  restored={...saved,revision:1,title:'Restored capture',notes:'Restored server note'};
  assert(saved.revision>restored.revision,'Restoration test needs a higher confirmed revision');
  await page.locator('#search').focus(); await foreground();
  assert(await page.locator('#edit-notes').inputValue()==='Restored server note','Confirmed receipt permanently masked restored detail');
  assert(await page.locator('#items').textContent().then(s=>s.includes('Restored capture')),'Confirmed receipt permanently masked restored list');
  assert(await page.evaluate(()=>localStorage.length===0 && sessionStorage.length===0),'Refresh persisted browser data');
  restored=null;
  await page.screenshot({path:'output/playwright/inbox-refresh.png',fullPage:true});
  const result={passed:true,elapsed_ms:Date.now()-started,scenarios:12,restoration:'injected lower-revision HTTP responses'};
  await page.evaluate(result=>{window.__inboxRefreshResult=result;},result);
  return result;
}
