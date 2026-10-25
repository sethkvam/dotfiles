// Shared store, API client, formatting and controls for the limit-watch portal.
// Filtering never happens here: counts and would-send flags come from the
// watcher's own would_send() through /api/preview.

export const DAY = 86400;
export const now = () => Date.now() / 1000;

// ---- formatting (device local time, like the Mac's notifications) ----
const dtf = (options) => new Intl.DateTimeFormat('en-US', options);
const F = {
  time: dtf({ hour: 'numeric', minute: '2-digit' }),
  secs: dtf({ hour: 'numeric', minute: '2-digit', second: '2-digit' }),
  wd: dtf({ weekday: 'short' }),
  md: dtf({ month: 'short', day: 'numeric' }),
  key: dtf({ year: 'numeric', month: '2-digit', day: '2-digit' }),
};
const ms = (t) => t * 1000;
export const time = (t) => F.time.format(ms(t));
export const seconds = (t) => F.secs.format(ms(t));
export const weekday = (t) => F.wd.format(ms(t));
export const monthDay = (t) => F.md.format(ms(t));
export const dayKey = (t) => F.key.format(ms(t));
export function startOfDay(t) {
  const d = new Date(ms(t));
  d.setHours(0, 0, 0, 0);
  return d.getTime() / 1000;
}
export function dayLabel(t) {
  const d = dayKey(t);
  if (d === dayKey(now())) return 'Today';
  if (d === dayKey(now() - DAY)) return 'Yesterday';
  if (d === dayKey(now() + DAY)) return 'Tomorrow';
  return `${weekday(t)} ${monthDay(t)}`;
}
export function when(t) {
  const label = dayLabel(t);
  if (['Today', 'Yesterday', 'Tomorrow'].includes(label)) return `${label} ${time(t)}`;
  return Math.abs(t - now()) < 6 * DAY ? `${weekday(t)} ${time(t)}` : `${label}, ${time(t)}`;
}
export function span(s) {
  const m = Math.max(1, Math.round(Math.abs(s) / 60));
  if (m < 60) return `${m}m`;
  if (m < 1440) return `${Math.floor(m / 60)}h${m % 60 ? ` ${m % 60}m` : ''}`;
  const h = Math.floor((m % 1440) / 60);
  return `${Math.floor(m / 1440)}d${h ? ` ${h}h` : ''}`;
}
export const rel = (t) => (t >= now() ? `in ${span(t - now())}` : `${span(now() - t)} ago`);
export const isoSeconds = (iso) => (iso ? Date.parse(iso) / 1000 : null);
export const esc = (s) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
export const clone = (o) => JSON.parse(JSON.stringify(o));
// Key-order-independent comparison: the server returns sorted keys.
export function stable(value) {
  if (Array.isArray(value)) return `[${value.map(stable).join(',')}]`;
  if (value && typeof value === 'object') return `{${Object.keys(value).sort().map((k) => `${JSON.stringify(k)}:${stable(value[k])}`).join(',')}}`;
  return JSON.stringify(value);
}

export const PRIORITIES = [
  { v: 1, label: 'Min', hint: 'Silent, folded under “Other notifications”' },
  { v: 2, label: 'Low', hint: 'Silent, waits in the notification drawer' },
  { v: 3, label: 'Default', hint: 'Normal sound and vibration' },
  { v: 4, label: 'High', hint: 'Long vibration and a banner' },
  { v: 5, label: 'Urgent', hint: 'Repeated vibration bursts and a banner' },
];
export const PNAME = Object.fromEntries(PRIORITIES.map((p) => [p.v, p.label]));
export const ICON = { reset: '↺', timing: '⇥', bank_available: '◆', bank_expiry: '⌛', news: '✦', forecast: '◔', health: '!', test: '✓' };
export const GROUPS = [
  { id: 'meters', name: 'Account meters', rules: ['reset', 'timing'], sources: ['codex', 'claude'] },
  { id: 'banked', name: 'Banked resets', rules: ['bank_available', 'bank_expiry'], sources: [] },
  { id: 'outside', name: 'News & forecasts', rules: ['news', 'forecast'], sources: ['announcements', 'resetbeacon'] },
  { id: 'monitor', name: 'Watcher health', rules: ['health'], sources: [] },
];
export const SHIFT_LABELS = { 0: 'Any change', 3600: '1 hour or more', 21600: '6 hours or more', 86400: '1 day or more' };
export const SHORT = { 432000: '5d', 259200: '3d', 172800: '2d', 86400: '1d', 28800: '8h', 3600: '1h', 1200: '20m' };
export const ruleName = (id) => (id === 'test' ? 'Test notification' : store.catalog?.[id]?.name || 'Notification');

// ---- API ----
async function request(method, path, body) {
  const options = { method, headers: {} };
  if (body !== undefined) {
    options.headers['Content-Type'] = 'application/json';
    options.headers['X-Limit-Watch'] = '1';
    options.body = JSON.stringify(body);
  }
  const response = await fetch(path, options);
  const data = await response.json().catch(() => ({}));
  if (!response.ok) {
    const error = new Error(data.error || `Request failed (${response.status})`);
    error.status = response.status;
    error.data = data;
    throw error;
  }
  return data;
}
export const api = {
  get: (path) => request('GET', path),
  put: (path, body) => request('PUT', path, body),
  post: (path, body = {}) => request('POST', path, body),
};

// ---- store ----
export const store = {
  loaded: false, error: null,
  live: null, draft: null, catalog: null, options: null, rulesError: null,
  state: null, history: [], upcoming: [], preview: null, presetCounts: {},
};
const listeners = new Set();
export const onChange = (fn) => listeners.add(fn);
export const emit = () => listeners.forEach((fn) => fn());
export const dirty = () => !!store.draft && stable(store.draft) !== stable(store.live);

function setRules(payload) {
  store.live = payload.rules;
  store.draft = clone(payload.rules);
  store.catalog = payload.catalog;
  store.options = payload.options;
  store.rulesError = payload.rulesError;
}
export async function loadAll() {
  try {
    const [rules, state, history, upcoming] = await Promise.all([
      api.get('/api/rules'), api.get('/api/state'), api.get('/api/history?days=7'), api.get('/api/upcoming'),
    ]);
    setRules(rules);
    store.state = state;
    store.history = history.items;
    store.upcoming = upcoming.items;
    store.loaded = true;
    store.error = null;
    await refreshPreview();
  } catch (error) {
    store.error = error.message;
  }
  emit();
}
export async function refreshLive() {
  try {
    const [state, history, upcoming] = await Promise.all([
      api.get('/api/state'), api.get('/api/history?days=7'), api.get('/api/upcoming'),
    ]);
    Object.assign(store, { state, history: history.items, upcoming: upcoming.items, error: null });
    if (!dirty()) setRules(await api.get('/api/rules'));
    await refreshPreview();
  } catch (error) {
    store.error = error.message;
  }
  emit();
}
let previewTimer = null;
let previewSeq = 0;
export async function refreshPreview() {
  const seq = ++previewSeq;
  try {
    const result = await api.post('/api/preview', store.draft);
    if (seq === previewSeq) store.preview = result;
  } catch (error) {
    if (seq === previewSeq) store.preview = null;
  }
}
export function draftChanged() {
  emit();
  clearTimeout(previewTimer);
  previewTimer = setTimeout(async () => { await refreshPreview(); emit(); }, 150);
}
export async function save(document = store.draft) {
  const before = clone(store.live);
  try {
    const saved = await api.put('/api/rules', { ...document, revision: store.live.revision });
    setRules(saved);
    await refreshPreview();
    const upcoming = await api.get('/api/upcoming');
    store.upcoming = upcoming.items;
    if (Object.keys(store.presetCounts).length) refreshPresetCounts();
    emit();
    return before;
  } catch (error) {
    if (error.status === 409 && error.data?.rules) setRules(error.data);
    await refreshPreview();
    emit();
    toast(error.message);
    return null;
  }
}
export function discard() {
  store.draft = clone(store.live);
  draftChanged();
}
// Upcoming alerts and would-send flags for the current draft (or live rules).
export const upcomingView = () => (store.preview ? store.preview.upcoming : store.upcoming);
export function historyFlags() {
  return new Map((store.preview?.history || []).map((item) => [item.id, item.wouldSend]));
}

// ---- presets (Pocket) ----
export const WINDOW_ORDER = ['codex.weekly', 'codex.five_hour', 'claude.weekly', 'claude.five_hour'];
const ALL_WINDOWS = WINDOW_ORDER;
const ALL_THRESHOLDS = [432000, 259200, 172800, 86400, 28800, 3600, 1200];
export const PRESETS = [
  {
    id: 'essential', name: 'Essential', blurb: 'Weekly resets, last-call expiry reminders, and failures.',
    rules: {
      reset: { on: true, windows: { 'codex.weekly': true, 'codex.five_hour': false, 'claude.weekly': true, 'claude.five_hour': false } },
      timing: { on: false, minShiftSeconds: 0 }, bank_available: { on: true },
      bank_expiry: { on: true, thresholds: [86400, 3600] }, news: { on: false },
      forecast: { on: false, percent: 80 }, health: { on: true, afterMinutes: 30 },
    },
  },
  {
    id: 'balanced', name: 'Balanced', blurb: 'Adds reset-time moves of 6 hours or more, Codex five-hour resets, news and forecasts.',
    rules: {
      reset: { on: true, windows: { 'codex.weekly': true, 'codex.five_hour': true, 'claude.weekly': true, 'claude.five_hour': false } },
      timing: { on: true, minShiftSeconds: 21600 }, bank_available: { on: true },
      bank_expiry: { on: true, thresholds: [259200, 86400, 28800, 3600] }, news: { on: true },
      forecast: { on: true, percent: 80 }, health: { on: true, afterMinutes: 15 },
    },
  },
  {
    id: 'everything', name: 'Everything', blurb: 'Every rule, window and reminder: the watcher’s original behavior.',
    rules: {
      reset: { on: true, windows: Object.fromEntries(ALL_WINDOWS.map((w) => [w, true])) },
      timing: { on: true, minShiftSeconds: 0 }, bank_available: { on: true },
      bank_expiry: { on: true, thresholds: ALL_THRESHOLDS }, news: { on: true },
      forecast: { on: true, percent: 80 }, health: { on: true, afterMinutes: 15 },
    },
  },
];
// Presets change what fires, not priorities or channels.
export function presetDocument(base, preset) {
  const doc = clone(base);
  Object.entries(preset.rules).forEach(([id, settings]) => Object.assign(doc.rules[id], clone(settings)));
  return doc;
}
export function currentPreset(doc) {
  const strip = (d) => stable(Object.fromEntries(Object.entries(d.rules)
    .map(([id, r]) => [id, { ...r, priority: 0, channels: 0, cooldownHours: 0 }])));
  const mine = strip(doc);
  return PRESETS.find((p) => strip(presetDocument(doc, p)) === mine)?.id || 'custom';
}
export async function refreshPresetCounts() {
  const results = await Promise.all(PRESETS.map((p) => api.post('/api/preview', presetDocument(store.live, p)).catch(() => null)));
  PRESETS.forEach((p, i) => { store.presetCounts[p.id] = results[i]?.counts.wouldSend; });
  emit();
}

// ---- controls ----
export const sw = (on, act, attrs = '', label = '') =>
  `<button class="sw" type="button" role="switch" aria-checked="${!!on}" data-act="${act}" ${attrs} aria-label="${esc(label)}"><span class="sw-knob"></span></button>`;
export const prioritySeg = (id, p) =>
  `<div class="seg" role="group" aria-label="Priority">${PRIORITIES.map((x) =>
    `<button type="button" class="p${x.v}" aria-pressed="${p === x.v}" data-act="rule-priority" data-rule="${id}" data-p="${x.v}" title="${esc(x.hint)}">${x.label}</button>`).join('')}</div>`;
export const channelToggles = (id, r) =>
  `<div class="knob-row">${[['ntfy', 'iPhone · ntfy'], ['mac', 'Mac']].map(([c, l]) =>
    `<button type="button" class="tog" aria-pressed="${r.channels[c]}" data-act="rule-channel" data-rule="${id}" data-ch="${c}">${l}</button>`).join('')}</div>`;

export function sentCount(rule, window) {
  return store.history.filter((h) => h.status === 'sent' && h.rule === rule && (!window || h.window === window)).length;
}
export function knobs(id, r) {
  const o = store.options;
  const state = store.state;
  if (id === 'reset') {
    const reported = new Set((state?.windows || []).map((w) => w.id));
    return `<div class="knob"><span class="knob-label">Windows</span><div class="knob-row">${WINDOW_ORDER.map((w) => [w, o.windows[w]]).map(([w, label]) =>
      `<button type="button" class="tog" aria-pressed="${r.windows[w]}" data-act="rule-window" data-rule="reset" data-w="${w}">${label} <span class="n num">${sentCount('reset', w)}</span></button>`).join('')}</div>
      <span class="knob-hint">Counts are alerts sent in the last 7 days.${reported.has('codex.five_hour') ? '' : ' Codex isn’t reporting a five-hour window right now.'}</span></div>`;
  }
  if (id === 'timing') {
    return `<div class="knob"><label class="knob-label" for="k-shift">Announce when the reset time moves by</label>
      <div class="knob-row"><select id="k-shift" class="select" data-act="rule-param" data-rule="timing" data-param="minShiftSeconds">${o.minShiftSeconds.map((v) =>
      `<option value="${v}" ${r.minShiftSeconds === v ? 'selected' : ''}>${SHIFT_LABELS[v] || `${v / 3600} hours`}</option>`).join('')}</select></div>
      <span class="knob-hint">The first announcement for a window always counts as a change.</span></div>`;
  }
  if (id === 'bank_expiry') {
    return `<div class="knob"><span class="knob-label">Remind me before expiry</span><div class="knob-row">${o.thresholds.map(([s, label]) =>
      `<button type="button" class="tog num" aria-pressed="${r.thresholds.includes(s)}" data-act="rule-threshold" data-rule="bank_expiry" data-th="${s}" title="${esc(label)}">${SHORT[s]}</button>`).join('')}</div>
      <span class="knob-hint">If several pass while the Mac sleeps, only the most urgent one you keep is sent.</span></div>`;
  }
  if (id === 'forecast') {
    const f = state?.forecast;
    return `<div class="knob"><label class="knob-label" for="k-pct">Alert when the 48-hour chance reaches</label>
      <div class="range"><input id="k-pct" type="range" min="50" max="95" step="5" value="${r.percent}" data-act="rule-param" data-rule="forecast" data-param="percent"><span class="num">${r.percent}%</span></div></div>
      <div class="knob"><label class="knob-label" for="k-cool">At most one advisory per</label>
      <div class="knob-row"><select id="k-cool" class="select" data-act="rule-param" data-rule="forecast" data-param="cooldownHours">${o.cooldownHours.map((h) =>
      `<option value="${h}" ${r.cooldownHours === h ? 'selected' : ''}>${h} hours</option>`).join('')}</select></div>
      <span class="knob-hint">${f ? `Current forecast: ${f.h48}% within 48 hours.` : 'No current ResetBeacon forecast.'}</span></div>`;
  }
  if (id === 'health') {
    return `<div class="knob"><label class="knob-label" for="k-after">Alert after a source has failed for</label>
      <div class="knob-row"><select id="k-after" class="select" data-act="rule-param" data-rule="health" data-param="afterMinutes">${o.afterMinutes.map((m) =>
      `<option value="${m}" ${r.afterMinutes === m ? 'selected' : ''}>${m} minutes</option>`).join('')}</select></div>
      <span class="knob-hint">A source that recovers between polls never reaches this bar.</span></div>`;
  }
  if (id === 'news') return '<span class="knob-hint">Matches “reset” beside usage, quota or allowance wording. Only OpenAI links are sent.</span>';
  if (id === 'bank_available') {
    const count = state?.banks?.codex?.availableCount;
    return `<span class="knob-hint">${count == null ? 'Codex hasn’t reported a banked count yet.' : `Codex currently reports ${count} banked reset${count === 1 ? '' : 's'}.`}</span>`;
  }
  return '';
}

// Applies a shared control to a rules document. Returns a short description, or null.
export function applyAct(doc, el) {
  const act = el.dataset.act;
  const id = el.dataset.rule;
  const r = id && doc.rules[id];
  const name = id && ruleName(id);
  switch (act) {
    case 'rule-toggle': r.on = !r.on; return `${name} ${r.on ? 'on' : 'muted'}`;
    case 'rule-priority': r.priority = Number(el.dataset.p || el.value); return `${name}: ${PNAME[r.priority]} priority`;
    case 'rule-channel': r.channels[el.dataset.ch] = !r.channels[el.dataset.ch]; return `${name}: ${el.dataset.ch === 'ntfy' ? 'iPhone' : 'Mac'} ${r.channels[el.dataset.ch] ? 'on' : 'off'}`;
    case 'rule-window': r.windows[el.dataset.w] = !r.windows[el.dataset.w]; return `${store.options.windows[el.dataset.w]} resets ${r.windows[el.dataset.w] ? 'on' : 'off'}`;
    case 'rule-threshold': {
      const s = Number(el.dataset.th);
      r.thresholds = r.thresholds.includes(s) ? r.thresholds.filter((x) => x !== s) : [...r.thresholds, s].sort((a, b) => b - a);
      return 'Expiry reminders updated';
    }
    case 'rule-param': r[el.dataset.param] = Number(el.value); return `${name} updated`;
    case 'channel-toggle': doc.channels[el.dataset.ch] = !doc.channels[el.dataset.ch]; return `${el.dataset.ch === 'ntfy' ? 'iPhone delivery' : 'Mac notifications'} ${doc.channels[el.dataset.ch] ? 'on' : 'paused'}`;
    case 'quiet-toggle': doc.quietHours.on = !doc.quietHours.on; return `Quiet hours ${doc.quietHours.on ? 'on' : 'off'}`;
    case 'quiet-urgent': doc.quietHours.urgentBreaksThrough = !doc.quietHours.urgentBreaksThrough; return 'Quiet hours updated';
    case 'quiet-time': if (el.value) doc.quietHours[el.dataset.which] = el.value; return 'Quiet hours updated';
    default: return null;
  }
}

// Human-readable differences between two rules documents (for the save bar).
function flatten(o, prefix = '', out = {}) {
  Object.entries(o).forEach(([k, v]) => {
    const p = prefix ? `${prefix}/${k}` : k;
    if (v && typeof v === 'object' && !Array.isArray(v)) flatten(v, p, out);
    else out[p] = Array.isArray(v) ? JSON.stringify(v) : v;
  });
  return out;
}
export function changes(a = store.live, b = store.draft) {
  if (!a || !b) return [];
  const fa = flatten(a);
  const fb = flatten(b);
  const onOff = (v) => (v ? 'on' : 'off');
  return Object.keys(fb).filter((k) => k !== 'revision' && fa[k] !== fb[k]).map((k) => {
    const [scope, id, field, sub] = k.split('/');
    const before = fa[k];
    const after = fb[k];
    if (scope === 'rules') {
      const name = ruleName(id);
      if (field === 'on') return `${name} ${after ? 'on' : 'muted'}`;
      if (field === 'priority') return `${name}: ${PNAME[before]} → ${PNAME[after]}`;
      if (field === 'channels') return `${name}: ${sub === 'ntfy' ? 'iPhone' : 'Mac'} ${onOff(after)}`;
      if (field === 'windows') return `${store.options.windows[sub]} resets ${onOff(after)}`;
      if (field === 'thresholds') return `Expiry reminders: ${JSON.parse(after).map((x) => SHORT[x]).join(' ') || 'none'}`;
      if (field === 'minShiftSeconds') return `Reset-time moves: ${SHIFT_LABELS[after].toLowerCase()}`;
      if (field === 'percent') return `Forecast threshold ${before}% → ${after}%`;
      if (field === 'cooldownHours') return `Forecast cooldown ${before}h → ${after}h`;
      if (field === 'afterMinutes') return `Health alert after ${after} min`;
    }
    if (scope === 'channels') return `${id === 'ntfy' ? 'iPhone delivery' : 'Mac notifications'} ${onOff(after)}`;
    if (scope === 'quietHours') {
      if (id === 'on') return `Quiet hours ${onOff(after)}`;
      if (id === 'urgentBreaksThrough') return `Urgent alerts ${after ? 'break through' : 'wait'} during quiet hours`;
      return `Quiet hours ${id === 'from' ? 'start' : 'end'} ${after}`;
    }
    return `${k}: ${before} → ${after}`;
  });
}

// ---- DOM ----
// Morphs children toward new HTML, keeping nodes so transitions run and focus
// and scroll positions survive re-renders.
function morph(from, to) {
  const a = [...from.childNodes];
  const b = [...to.childNodes];
  b.forEach((y, i) => {
    const x = a[i];
    if (!x) { from.appendChild(y); return; }
    if (x.nodeType !== y.nodeType || x.nodeName !== y.nodeName || (x.nodeType === 1 && x.getAttribute('data-key') !== y.getAttribute('data-key'))) {
      from.replaceChild(y, x); return;
    }
    if (x.nodeType !== 1) { if (x.nodeValue !== y.nodeValue) x.nodeValue = y.nodeValue; return; }
    [...x.attributes].forEach(({ name }) => { if (!y.hasAttribute(name)) x.removeAttribute(name); });
    [...y.attributes].forEach(({ name, value }) => { if (x.getAttribute(name) !== value) x.setAttribute(name, value); });
    morph(x, y);
    if ((x.tagName === 'INPUT' || x.tagName === 'SELECT') && document.activeElement !== x) x.value = y.value;
  });
  for (let i = a.length - 1; i >= b.length; i -= 1) from.removeChild(a[i]);
}
export function patch(root, html) {
  const next = document.createElement(root.tagName);
  next.innerHTML = html;
  morph(root, next);
}

export function toast(text, action) {
  let host = document.querySelector('.toast-host');
  if (!host) {
    host = document.createElement('div');
    host.className = 'toast-host';
    host.setAttribute('role', 'status');
    document.body.appendChild(host);
  }
  const el = document.createElement('div');
  el.className = 'toast';
  el.textContent = text;
  if (action) {
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = action.label;
    button.addEventListener('click', () => { action.run(); el.remove(); });
    el.appendChild(button);
  }
  host.appendChild(el);
  setTimeout(() => { el.classList.add('out'); setTimeout(() => el.remove(), 160); }, action ? 5000 : 2400);
}
export const typing = (e) => /^(INPUT|TEXTAREA|SELECT)$/.test(e.target.tagName) || e.target.isContentEditable;
