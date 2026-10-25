// Settings (/settings): every rule on one dense sheet. Edits share the draft
// with Horizon and are written to rules.json only through the save bar.
import {
  DAY, now, esc, when, store, dirty, sw, knobs, ruleName, PRIORITIES, GROUPS, startOfDay,
} from './core.js';

function daily(rule) {
  const start = startOfDay(now()) - 6 * DAY;
  const out = Array(7).fill(0);
  store.history.forEach((h) => {
    if (h.status !== 'sent' || h.rule !== rule) return;
    const i = Math.floor((h.at - start) / DAY);
    if (i >= 0 && i < 7) out[i] += 1;
  });
  return out;
}

export const Settings = {
  ui: { open: new Set() },
  row(id) {
    const r = store.draft.rules[id];
    const counts = daily(id);
    const max = Math.max(1, ...counts);
    const total = counts.reduce((a, b) => a + b, 0);
    const kept = store.preview?.counts.byRule[id]?.wouldSend;
    const actual = store.preview?.counts.byRule[id]?.actual;
    const open = this.ui.open.has(id);
    const latest = store.history.find((h) => h.rule === id);
    const catalog = store.catalog[id];
    return `
      <div class="sb-row fam-${id} ${r.on ? '' : 'is-off'}" id="rule-${id}" data-key="row-${id}">
        ${sw(r.on, 'rule-toggle', `data-rule="${id}"`, `${catalog.name} enabled`)}
        <div class="sb-name"><b>${esc(catalog.name)}</b><span>${esc(catalog.trigger)}</span></div>
        <div class="sb-spark" title="${total} sent in the last 7 days">
          <span class="sb-bars">${counts.map((n) => `<i style="transform: scaleY(${Math.max(n / max, 0.06)})" ${n ? '' : 'data-zero'}></i>`).join('')}</span>
          <span class="num">${dirty() && kept != null && kept !== actual ? `<s>${actual}</s> ${kept}` : total}</span>
        </div>
        <select class="select sb-prio p${r.priority}" aria-label="${esc(catalog.name)} priority" data-act="rule-priority" data-rule="${id}">
          ${PRIORITIES.map((p) => `<option value="${p.v}" ${p.v === r.priority ? 'selected' : ''}>${p.label}</option>`).join('')}
        </select>
        <div class="sb-ch">${[['ntfy', 'iPhone'], ['mac', 'Mac']].map(([c, l]) =>
          `<button type="button" class="tog" aria-pressed="${r.channels[c]}" data-act="rule-channel" data-rule="${id}" data-ch="${c}">${l}</button>`).join('')}</div>
        <button type="button" class="sb-more" aria-expanded="${open}" aria-label="${esc(catalog.name)} details" data-act="expand" data-rule="${id}"><span aria-hidden="true">⌄</span></button>
      </div>
      ${open ? `<div class="sb-expand fam-${id}" data-key="exp-${id}">
        <div class="knobs">${knobs(id, r) || '<span class="knob-hint">No extra settings.</span>'}</div>
        <div class="sb-example">
          <span class="knob-label">Latest alert${latest ? ` · ${when(latest.at)}${latest.status === 'muted' ? ' · muted' : ''}` : ''}</span>
          ${latest ? `<div class="sb-notif"><b>${esc(latest.title)}</b><p>${esc(latest.message)}</p></div>` : '<p class="knob-hint">None logged in the last 7 days.</p>'}
          <button type="button" class="btn" data-act="send-test" data-rule="${id}">Send a test</button>
        </div>
      </div>` : ''}`;
  },
  html() {
    const d = store.draft;
    const state = store.state;
    const counts = store.preview?.counts;
    const sources = Object.fromEntries(state.sources.map((s) => [s.id, s]));
    const pill = (s) => `<span class="health ${s.status}" title="${esc(s.how)}">${esc(s.name)} · ${esc(sourceNote(s))}</span>`;
    const ntfy = state.delivery.ntfy;
    const banks = state.banks || {};
    const groups = GROUPS.map((g) => {
      let health = g.sources.map((id) => sources[id]).filter(Boolean).map(pill).join('');
      if (g.id === 'banked') {
        health = Object.entries(banks).sort(([a]) => (a === 'codex' ? -1 : 1)).map(([p, b]) => `<span class="health ${b.availableCount == null ? 'warn' : ''}" title="${esc(b.reason || '')}">${p === 'codex' ? 'Codex' : 'Claude'} · ${b.availableCount == null ? 'unknown' : `${b.availableCount} banked`}</span>`).join('');
      }
      if (g.id === 'monitor') {
        const healthy = state.sources.filter((s) => s.status === 'ok').length;
        health = `<span class="health ${healthy === state.sources.length ? '' : 'down'}">${healthy} of ${state.sources.length} sources healthy</span>`;
      }
      return `<section class="sb-sec" data-key="g-${g.id}">
        <div class="sb-sec-head"><h2>${g.name}</h2><div class="sb-health">${health}</div></div>
        <div class="sb-card">${g.rules.map((id) => this.row(id)).join('')}</div>
      </section>`;
    }).join('');
    return `
      <div class="sb">
        <header class="sb-head">
          <div>
            <h1>Notification rules</h1>
            <p class="muted">Saved to <span class="mono">~/.config/codex-limit-watch/rules.json</span> · revision ${store.live.revision}</p>
          </div>
          <div class="sb-impact" aria-live="polite">
            <span class="knob-label">Last 7 days with these rules</span>
            <span class="sb-impact-n num">${counts ? `${counts.wouldSend !== counts.sentActual ? `<s>${counts.sentActual}</s> ` : ''}<b>${counts.wouldSend}</b> alerts` : '—'}</span>
          </div>
        </header>
        ${store.rulesError ? `<div class="notice error">${esc(store.rulesError)}. Saving here replaces the file.</div>` : ''}
        ${ntfy.approved ? '' : `<div class="notice">iPhone delivery isn’t approved yet${ntfy.configured ? '' : ' (no ntfy configuration)'}. Run <code>codex-limit-watch ${ntfy.configured ? 'enable-ntfy' : 'configure-ntfy'}</code> on the Mac; this page never changes that setting.</div>`}
        <section class="sb-sec">
          <div class="sb-sec-head"><h2>Delivery</h2><div class="sb-health"><span class="health ${state.pending.length ? 'warn' : ''}">${state.pending.length ? `${state.pending.length} queued` : 'Queue empty'} · checked ${state.lastCheckedAt ? when(Date.parse(state.lastCheckedAt) / 1000) : 'never'}</span></div></div>
          <div class="sb-card">
            <div class="sb-drow">
              <div class="sb-name"><b>iPhone · ntfy</b><span>${ntfy.configured ? `<span class="mono">${esc(ntfy.server || '')}/${esc(ntfy.topic || '')}</span> · the topic is a shared secret` : 'Not configured'}</span></div>
              <button type="button" class="btn" data-act="send-test">Send test</button>
              ${sw(d.channels.ntfy, 'channel-toggle', 'data-ch="ntfy"', 'iPhone delivery')}
            </div>
            <div class="sb-drow">
              <div class="sb-name"><b>Mac · Notification Center</b><span>Sound “${esc(state.delivery.mac.sound)}” · only while you’re logged in</span></div>
              ${sw(d.channels.mac, 'channel-toggle', 'data-ch="mac"', 'Mac notifications')}
            </div>
            <div class="sb-drow">
              <div class="sb-name"><b>Quiet hours</b><span>Hold alerts and deliver them when quiet hours end</span></div>
              <div class="sb-quiet ${d.quietHours.on ? '' : 'is-off'}">
                <input type="time" class="select" aria-label="Quiet from" value="${d.quietHours.from}" data-act="quiet-time" data-which="from">
                <span class="muted">to</span>
                <input type="time" class="select" aria-label="Quiet until" value="${d.quietHours.to}" data-act="quiet-time" data-which="to">
                <button type="button" class="tog" aria-pressed="${d.quietHours.urgentBreaksThrough}" data-act="quiet-urgent">Urgent breaks through</button>
              </div>
              ${sw(d.quietHours.on, 'quiet-toggle', '', 'Quiet hours')}
            </div>
          </div>
        </section>
        ${groups}
      </div>`;
  },
  act(act, el) {
    if (act === 'expand') {
      const id = el.dataset.rule;
      if (this.ui.open.has(id)) this.ui.open.delete(id); else this.ui.open.add(id);
      return true;
    }
    return false;
  },
  mount(root) {
    // Deep links from Horizon open and reveal one rule.
    const id = location.hash.replace('#rule-', '');
    if (store.catalog?.[id]) {
      this.ui.open.add(id);
      requestAnimationFrame(() => root.querySelector(`#rule-${id}`)?.scrollIntoView({ block: 'center' }));
    }
    return () => {};
  },
};

export function sourceNote(s) {
  if (s.status === 'down') return `failing since ${when(s.errorSince)}`;
  if (s.lastError) return s.lastError;
  if (s.recentErrors) return `${s.recentErrors} failed read${s.recentErrors === 1 ? '' : 's'} in the last hour`;
  return s.lastSuccessAt ? `read ${when(Date.parse(s.lastSuccessAt) / 1000)}` : 'not read yet';
}
