// Routing, chrome and the shared save bar. Desktop: Horizon at /, Settings at
// /settings. Phones (700px or narrower): Pocket at /, Settings at /settings.
import {
  store, onChange, loadAll, refreshLive, refreshPresetCounts, dirty, changes, applyAct, draftChanged, save,
  discard, patch, toast, esc, when, api, PNAME,
} from './core.js';
import { Horizon } from './horizon.js';
import { Settings } from './settings.js';
import { Pocket } from './pocket.js';

const phone = matchMedia('(max-width: 700px)');
const root = document.getElementById('app');
let view = null;
let cleanup = null;
let reviewOpen = false;

const pick = () => (location.pathname === '/settings' ? Settings : phone.matches ? Pocket : Horizon);

function chrome(inner) {
  if (view === Pocket) return inner; // Pocket owns the whole phone screen.
  const state = store.state;
  const attention = state.sources.filter((s) => s.status !== 'ok');
  const list = changes();
  const counts = store.preview?.counts;
  const onSettings = location.pathname === '/settings';
  return `
    <header class="topbar" data-key="topbar">
      <a class="brand" href="/" data-nav="/"><span class="brand-mark" aria-hidden="true"></span>Limit watch</a>
      <nav class="tabs" aria-label="Views">
        <a href="/" data-nav="/" ${onSettings ? '' : 'aria-current="page"'}>${phone.matches ? 'Overview' : 'Timeline'}</a>
        <a href="/settings" data-nav="/settings" ${onSettings ? 'aria-current="page"' : ''}>Settings</a>
      </nav>
      <div class="topbar-status">
        <span class="health ${attention.some((s) => s.status === 'down') ? 'down' : attention.length ? 'warn' : ''}">${attention.length ? `${attention.map((s) => s.name).join(', ')} need${attention.length === 1 ? 's' : ''} attention` : 'All sources OK'}</span>
        <span>Checked ${state.lastCheckedAt ? when(Date.parse(state.lastCheckedAt) / 1000) : 'never'}</span>
      </div>
    </header>
    <main class="page" data-key="page-${onSettings ? 'settings' : 'horizon'}">${inner}</main>
    <div class="savebar" data-key="savebar" data-open="${list.length > 0}" ${list.length ? '' : 'inert'} role="region" aria-label="Unsaved changes">
      ${reviewOpen && list.length ? `<ul class="savebar-review">${list.map((c) => `<li>${esc(c)}</li>`).join('')}</ul>` : ''}
      <div class="savebar-row">
        <button type="button" class="savebar-count" data-act="review" aria-expanded="${reviewOpen}"><b class="num">${list.length}</b> unsaved ${list.length === 1 ? 'change' : 'changes'}${counts && counts.wouldSend !== counts.sentActual ? ` <small>· ${counts.sentActual} → ${counts.wouldSend} alerts last week</small>` : ''} <span aria-hidden="true">${reviewOpen ? '⌄' : '⌃'}</span></button>
        <button type="button" class="btn btn-ghost" data-act="discard">Discard</button>
        <button type="button" class="btn btn-primary" data-act="save">Save <kbd>⌘S</kbd></button>
      </div>
    </div>`;
}

function render() {
  if (!store.loaded) {
    root.innerHTML = `<p class="loading">${store.error ? `Couldn’t load the portal: ${esc(store.error)}` : 'Loading…'}</p>`;
    return;
  }
  if (!view) return enter();
  patch(root, chrome(view.html()));
  view.afterRender?.(root);
}

function enter() {
  cleanup?.();
  view = pick();
  root.replaceChildren();
  view.enter?.(render);
  patch(root, chrome(view.html()));
  cleanup = view.mount?.(root, render) || null;
  render();
  if (view === Pocket) refreshPresetCounts();
}

function navigate(path) {
  history.pushState(null, '', path);
  enter();
  if (!location.hash) window.scrollTo(0, 0);
}

async function doSave() {
  if (!dirty()) return;
  const before = await save();
  reviewOpen = false;
  if (before) {
    render();
    toast('Saved · the watcher applies it within a minute', {
      label: 'Undo',
      run: async () => {
        store.draft = { ...before, revision: store.live.revision };
        if (await save()) toast('Undone');
      },
    });
  }
}

async function sendTest(rule) {
  try {
    const result = await api.post(`/api/test${rule ? `?rule=${encodeURIComponent(rule)}` : ''}`);
    const names = result.channels.map((c) => (c === 'ntfy' ? 'iPhone' : 'Mac')).join(' and ');
    toast(`Test sent to ${names} at ${PNAME[result.priority]} priority`);
    refreshLive();
  } catch (error) {
    toast(error.message);
  }
}

root.addEventListener('click', (e) => {
  const nav = e.target.closest('[data-nav]');
  if (nav && e.button === 0 && !e.metaKey && !e.ctrlKey && !e.shiftKey && !e.altKey) {
    e.preventDefault();
    navigate(nav.dataset.nav);
    return;
  }
  const el = e.target.closest('[data-act]');
  if (!el || !root.contains(el) || el.tagName === 'SELECT' || el.tagName === 'INPUT') return;
  const act = el.dataset.act;
  if (act === 'save') { doSave(); return; }
  if (act === 'discard') { discard(); reviewOpen = false; toast('Changes discarded'); return; }
  if (act === 'review') { reviewOpen = !reviewOpen; render(); return; }
  if (act === 'send-test') { sendTest(el.dataset.rule); return; }
  if (view.act?.(act, el, e)) { render(); return; }
  if (applyAct(store.draft, el) != null) draftChanged();
});
const onField = (e) => {
  const el = e.target.closest('[data-act]');
  if (!el || (el.tagName !== 'SELECT' && el.tagName !== 'INPUT')) return;
  if (view.act?.(el.dataset.act, el, e)) { render(); return; }
  if (applyAct(store.draft, el) != null) draftChanged();
};
root.addEventListener('input', onField);
root.addEventListener('change', onField);

document.addEventListener('keydown', (e) => {
  if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 's') {
    e.preventDefault();
    doSave();
  }
});
window.addEventListener('popstate', enter);
phone.addEventListener('change', enter);
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') refreshLive(); });
setInterval(() => { if (document.visibilityState === 'visible') refreshLive(); }, 60000);

onChange(render);
render();
loadAll();
