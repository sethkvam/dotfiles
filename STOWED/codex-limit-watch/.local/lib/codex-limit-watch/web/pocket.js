// Pocket (phone /): meters at a glance, a noise preset, and one sheet per rule.
// Switches and presets save immediately with Undo; sheet edits save on close.
import {
  esc, when, rel, time, store, dirty, upcomingView, sw, prioritySeg, channelToggles, knobs, applyAct,
  draftChanged, save, toast, ruleName, PRESETS, presetDocument, currentPreset, PRIORITIES, PNAME, ICON,
  SHORT, clone, now, GROUPS,
} from './core.js';
import { sourceNote } from './settings.js';

async function commit(message) {
  const before = await save();
  if (!before) return;
  toast(message, {
    label: 'Undo',
    run: async () => {
      store.draft = { ...before, revision: store.live.revision };
      if (await save()) toast('Undone');
    },
  });
}

export const Pocket = {
  ui: { sheet: null, closing: null, all: false },
  html() {
    const state = store.state;
    const live = store.live;
    const active = currentPreset(live);
    const coming = upcomingView().filter((u) => u.wouldSend);
    const next = coming[0];
    const after = next ? coming.filter((u) => u !== next && u.at < now() + 5 * 86400).length : 0;
    const meters = state.windows.map((w) => {
      const left = Math.round(100 - w.usedPercent);
      return `<div class="pk-meter ${left < 35 ? 'low' : ''}">
        <div class="pk-meter-top"><b>${esc(w.label)}</b><span class="num"><b>${left}%</b> left</span></div>
        <div class="pk-bar"><i style="transform:scaleX(${left / 100})"></i></div>
        <span class="pk-meter-sub">${w.resetsAt ? `Resets ${when(w.resetsAt).replace('Today', 'today')} · ${rel(w.resetsAt)}` : 'No reset scheduled until you use it'}</span>
      </div>`;
    }).join('') || '<p class="pk-empty">No account meters read yet.</p>';
    const codex = state.banks?.codex;
    const claude = state.banks?.claude;
    const firstGrant = codex?.grants?.find((g) => g.expiresAt);
    const banked = codex ? `<div class="pk-banked"><span class="pk-rule-icon fam-bank_available" aria-hidden="true">◆</span><span>
      <b>${codex.availableCount ?? 'Unknown'} Codex reset${codex.availableCount === 1 ? '' : 's'} banked</b>
      <small>${firstGrant ? `First expires ${when(firstGrant.expiresAt)}` : 'No expiry reported'} · Claude: ${claude?.availableCount ?? 'unknown'}</small></span></div>` : '';
    const ruleRows = GROUPS.flatMap((g) => g.rules).map((id) => {
      const r = live.rules[id];
      const n = store.preview?.counts.byRule[id]?.wouldSend ?? 0;
      return `<div class="pk-rule fam-${id}" data-key="r-${id}">
        <button type="button" class="pk-rule-open" data-act="sheet" data-rule="${id}">
          <span class="pk-rule-icon" aria-hidden="true">${ICON[id]}</span>
          <span class="pk-rule-text"><b>${esc(ruleName(id))}</b><small>${r.on ? `${PNAME[r.priority]} · ${n} last week` : 'Muted'}</small></span>
          <span class="pk-chev" aria-hidden="true">›</span>
        </button>
        ${sw(r.on, 'rule-toggle', `data-rule="${id}"`, `${ruleName(id)} enabled`)}
      </div>`;
    }).join('');
    const recent = store.history.slice(0, this.ui.all ? 15 : 4);
    const attention = state.sources.filter((s) => s.status !== 'ok');
    const counts = store.preview?.counts;
    return `
      <div class="pk">
        <div class="pk-col">
          <header class="pk-head">
            <h1>Limit watch</h1>
            <button type="button" class="pk-status" data-act="sheet" data-rule="__health"><span class="health ${attention.some((s) => s.status === 'down') ? 'down' : attention.length ? 'warn' : ''}"></span>${attention.length ? `${attention.length} need${attention.length === 1 ? 's' : ''} attention` : 'All sources OK'}</button>
          </header>
          ${store.rulesError ? `<div class="notice error">${esc(store.rulesError)}</div>` : ''}
          <section class="pk-card pk-meters" aria-label="Allowances">${meters}${banked}</section>
          <section class="pk-next fam-${next ? next.rule : 'test'}" aria-label="Next notification">
            <span class="pk-eyebrow">Next notification</span>
            ${next ? `<b class="num">${when(next.deliverAt)}</b><span>${esc(next.title)}${next.threshold ? ` · ${SHORT[next.threshold]} reminder` : ''}</span>
            <small>${next.holdUntil ? `Held for quiet hours from ${time(next.at)}. ` : ''}${after ? `Then ${after} more in the next 5 days.` : 'Nothing else scheduled this week.'}</small>`
            : '<b>Nothing scheduled</b><small>Resets you trigger by using an allowance still arrive.</small>'}
          </section>
          <section class="pk-section" aria-label="Noise level">
            <div class="pk-section-head"><h2>Noise level</h2>${active === 'custom' ? '<span class="pk-custom">Custom</span>' : ''}</div>
            <div class="pk-presets" role="radiogroup" aria-label="Noise level" data-active="${active}">
              <span class="pk-presets-hl" aria-hidden="true"></span>
              ${PRESETS.map((p) => `<button type="button" role="radio" aria-checked="${active === p.id}" data-act="preset" data-p="${p.id}">
                <b>${p.name}</b><span class="num">${store.presetCounts[p.id] ?? '–'}/wk</span></button>`).join('')}
            </div>
            <p class="pk-hint">${active === 'custom' ? 'Your own mix.' : esc(PRESETS.find((p) => p.id === active).blurb)}${counts ? ` Last week these rules would have sent <b class="num">${counts.wouldSend}</b> of the <b class="num">${counts.events}</b> logged alerts.` : ''}</p>
          </section>
          <section class="pk-section" aria-label="Rules">
            <div class="pk-section-head"><h2>Rules</h2></div>
            <div class="pk-card pk-rules">${ruleRows}</div>
          </section>
          <section class="pk-section" aria-label="Recent">
            <div class="pk-section-head"><h2>Recent</h2><button type="button" class="btn btn-ghost" data-act="send-test">Send test</button></div>
            <div class="pk-card pk-recent">${recent.length ? recent.map((h) => `<div class="pk-recent-item fam-${h.rule || 'test'} ${h.status === 'muted' ? 'is-muted' : ''}" data-key="${esc(h.id)}">
              <span class="pk-rule-icon" aria-hidden="true">${ICON[h.rule] || ICON.test}</span>
              <span><b>${esc(h.title)}</b><small>${h.status === 'muted' ? 'Muted · ' : ''}${esc(h.message)}</small></span>
              <time class="num">${when(h.at).replace('Yesterday', 'Yest.')}</time></div>`).join('')
              : '<p class="pk-empty">No alerts logged yet. The watcher records each one from now on.</p>'}
              ${store.history.length > 4 ? `<button type="button" class="pk-more" data-act="more">${this.ui.all ? 'Show less' : `Show ${Math.min(15, store.history.length) - 4} more`}</button>` : ''}
            </div>
          </section>
          <section class="pk-section" aria-label="Delivery">
            <div class="pk-section-head"><h2>Delivery</h2></div>
            <div class="pk-card pk-rules">
              <div class="pk-rule"><span class="pk-rule-text"><b>iPhone · ntfy</b><small class="mono">${state.delivery.ntfy.configured ? `${esc(state.delivery.ntfy.server)}/${esc(state.delivery.ntfy.topic)}${state.delivery.ntfy.approved ? '' : ' · not approved'}` : 'Not configured'}</small></span>${sw(live.channels.ntfy, 'channel-toggle', 'data-ch="ntfy"', 'iPhone delivery')}</div>
              <div class="pk-rule"><span class="pk-rule-text"><b>Mac</b><small>Notification Center · “${esc(state.delivery.mac.sound)}”</small></span>${sw(live.channels.mac, 'channel-toggle', 'data-ch="mac"', 'Mac notifications')}</div>
              <div class="pk-rule"><span class="pk-rule-text"><b>Quiet hours</b><small>${live.quietHours.from}–${live.quietHours.to}${live.quietHours.urgentBreaksThrough ? ' · urgent still rings' : ''}</small></span>${sw(live.quietHours.on, 'quiet-toggle', '', 'Quiet hours')}</div>
            </div>
          </section>
          <nav class="pk-links"><a href="/settings" data-nav="/settings">All settings</a></nav>
        </div>
        <div class="pk-scrim" data-open="${!!this.ui.sheet}" data-act="close"></div>
        <div class="pk-sheet" data-open="${!!this.ui.sheet}" role="dialog" aria-modal="true" aria-label="Rule settings" ${this.ui.sheet ? '' : 'inert'}>
          <div class="pk-grab" aria-hidden="true"><span></span></div>
          <div class="pk-sheet-body">${this.ui.sheet || this.ui.closing ? this.sheet(this.ui.sheet || this.ui.closing) : ''}</div>
        </div>
      </div>`;
  },
  sheet(id) {
    if (id === '__health') {
      return `<h2>Sources</h2><div class="pk-sources">${store.state.sources.map((s) => `<div class="pk-source"><span class="health ${s.status}"></span><span><b>${esc(s.name)}</b><small>${esc(sourceNote(s))}</small><small class="muted">${esc(s.how)}</small></span></div>`).join('')}</div>
        <button type="button" class="btn" data-act="close">Done</button>`;
    }
    const r = store.draft.rules[id];
    const latest = store.history.find((h) => h.rule === id);
    return `<div class="pk-sheet-head fam-${id}"><span class="pk-rule-icon" aria-hidden="true">${ICON[id]}</span><h2>${esc(ruleName(id))}</h2>${sw(r.on, 'rule-toggle', `data-rule="${id}"`, `${ruleName(id)} enabled`)}</div>
      <p class="pk-sheet-trigger">${esc(store.catalog[id].trigger)}</p>
      <div class="knobs ${r.on ? '' : 'is-off'}">
        <div class="knob"><span class="knob-label">How it arrives</span>${prioritySeg(id, r.priority)}<span class="knob-hint">${PRIORITIES.find((x) => x.v === r.priority).hint}</span></div>
        <div class="knob"><span class="knob-label">Where</span>${channelToggles(id, r)}</div>
        ${knobs(id, r)}
      </div>
      ${latest ? `<div class="pk-sheet-latest"><span class="knob-label">Latest · ${when(latest.at)}</span><p><b>${esc(latest.title)}</b><br>${esc(latest.message)}</p></div>` : ''}
      <div class="pk-sheet-actions"><button type="button" class="btn" data-act="send-test" data-rule="${id}">Send test</button><button type="button" class="btn btn-primary" data-act="close">Done</button></div>`;
  },
  // Returns true when handled; the app re-renders afterwards.
  act(act, el) {
    if (act === 'sheet') { this.opener = el; this.ui.closing = null; this.ui.sheet = el.dataset.rule; this.focusSheet = true; return true; }
    if (act === 'close') { this.close(); return true; }
    if (act === 'more') { this.ui.all = !this.ui.all; return true; }
    if (act === 'preset') {
      const preset = PRESETS.find((p) => p.id === el.dataset.p);
      store.draft = presetDocument(store.live, preset);
      commit(`${preset.name}: about ${store.presetCounts[preset.id] ?? '?'} a week`);
      return true;
    }
    const inSheet = !!el.closest('.pk-sheet');
    const message = applyAct(inSheet ? store.draft : (store.draft = clone(store.live)), el);
    if (message == null) return false;
    if (inSheet) draftChanged(); else commit(message);
    return true;
  },
  close() {
    if (!this.ui.sheet) return;
    // Keep the content while the sheet slides away, then clear it.
    this.ui.closing = this.ui.sheet;
    this.ui.sheet = null;
    clearTimeout(this.closeTimer);
    this.closeTimer = setTimeout(() => { this.ui.closing = null; this.rerender?.(); }, 300);
    if (dirty()) commit('Saved');
    this.opener?.focus({ preventScroll: true });
  },
  afterRender(root) {
    if (this.focusSheet) {
      this.focusSheet = false;
      requestAnimationFrame(() => root.querySelector('.pk-sheet .sw, .pk-sheet .btn')?.focus({ preventScroll: true }));
    }
  },
  mount(root, rerender) {
    this.rerender = rerender;
    const onKey = (e) => { if (e.key === 'Escape' && this.ui.sheet) { e.preventDefault(); this.close(); rerender(); } };
    document.addEventListener('keydown', onKey);
    const sheet = root.querySelector('.pk-sheet');
    let start = null;
    const down = (e) => {
      if (!e.target.closest('.pk-grab, .pk-sheet-head h2')) return;
      start = { y: e.clientY, t: performance.now() };
      sheet.setPointerCapture(e.pointerId);
      sheet.dataset.dragging = '';
    };
    const move = (e) => { if (start) sheet.style.transform = `translateY(${Math.max(0, e.clientY - start.y)}px)`; };
    const end = (e) => {
      if (!start) return;
      const dy = e.clientY - start.y;
      const velocity = dy / (performance.now() - start.t);
      start = null;
      delete sheet.dataset.dragging;
      sheet.style.transform = '';
      if (dy > 110 || velocity > 0.6) { this.close(); rerender(); }
    };
    sheet.addEventListener('pointerdown', down);
    sheet.addEventListener('pointermove', move);
    sheet.addEventListener('pointerup', end);
    sheet.addEventListener('pointercancel', end);
    return () => document.removeEventListener('keydown', onKey);
  },
};
