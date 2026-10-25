// Horizon (desktop /): seven days of logged alerts and seven days of scheduled
// ones on one timeline. Rule edits go into the shared draft, and the future
// half previews that draft through /api/preview.
import {
  DAY, now, esc, when, rel, time, weekday, monthDay, dayKey, store, dirty, historyFlags, upcomingView,
  sw, prioritySeg, channelToggles, knobs, ruleName, SHORT, PNAME,
} from './core.js';

const ORDER = ['codex.weekly', 'codex.five_hour', 'claude.weekly', 'claude.five_hour'];
const laneOf = (e) => {
  if (e.window && ORDER.includes(e.window)) return e.window;
  if (e.rule === 'bank_available' || e.rule === 'bank_expiry') return 'banked';
  if (e.rule === 'news' || e.rule === 'forecast') return 'outside';
  return 'monitor';
};
const upcomingKey = (u) => `u-${u.rule}-${u.window || u.grant || ''}-${u.threshold || ''}-${Math.round(u.at)}`;

export const Horizon = {
  ui: { sel: null, mounting: false },
  range() {
    const t = now();
    return { start: t - 7 * DAY, end: t + 7 * DAY, now: t };
  },
  events() {
    const flags = historyFlags();
    const isDirty = dirty();
    const { start, end } = this.range();
    const past = store.history.filter((h) => h.at >= start).map((h) => ({
      ...h, key: h.id, kind: 'sent', mutedThen: h.status === 'muted',
      live: h.status === 'muted' ? (isDirty ? flags.get(h.id) === true : false) : flags.get(h.id) !== false,
    }));
    const future = upcomingView().filter((u) => u.at <= end).map((u) => ({ ...u, key: upcomingKey(u), kind: 'planned', live: u.wouldSend }));
    return [...past, ...future];
  },
  lanes(events) {
    const reported = new Set((store.state.windows || []).map((w) => w.id));
    const used = new Set(events.map(laneOf));
    const windows = ORDER.filter((id) => reported.has(id) || used.has(id)).map((id) => ({ id, name: store.options.windows[id], meter: id }));
    const banks = store.state.banks || {};
    const bankText = Object.entries(banks).sort(([a], [b]) => (a === 'codex' ? -1 : b === 'codex' ? 1 : 0)).map(([p, b]) => `${p === 'codex' ? 'Codex' : 'Claude'} ${b.availableCount ?? 'unknown'}`).join(' · ') || 'No bank reported';
    const down = store.state.sources.filter((s) => s.status === 'down').length;
    const outside = store.state.sources.filter((s) => ['announcements', 'resetbeacon'].includes(s.id) && s.status !== 'ok');
    return [
      ...windows,
      { id: 'banked', name: 'Banked resets', sub: bankText },
      { id: 'outside', name: 'News & forecast', sub: outside.length ? outside.map((s) => `${s.name} ${s.status === 'down' ? 'down' : 'flaky'}`).join(' · ') : 'Sources healthy' },
      { id: 'monitor', name: 'Health & tests', sub: down ? `${down} source${down === 1 ? '' : 's'} down` : 'All sources answering' },
    ];
  },
  dot(e, x) {
    const cls = ['hz-dot', `fam-${e.rule || 'test'}`, e.kind, e.live ? '' : 'muted', e.mutedThen ? 'then' : '', e.holdUntil && e.live ? 'held' : '', this.ui.sel === e.key ? 'sel' : ''].join(' ');
    const what = e.kind === 'sent'
      ? (e.mutedThen ? 'Muted' : 'Sent') : (e.live ? 'Scheduled' : 'Muted');
    const label = `${what} ${when(e.at)}: ${e.title}`;
    const { end } = this.range();
    const hold = e.kind === 'planned' && e.holdUntil && e.live && e.holdUntil <= end
      ? `<span class="hz-hold" data-key="h-${e.key}" style="left:${x(e.at)}%;width:${x(e.holdUntil) - x(e.at)}%"></span><span class="hz-heldat fam-${e.rule}" data-key="ha-${e.key}" style="left:${x(e.holdUntil)}%"></span>`
      : '';
    return `${hold}<button type="button" class="${cls}" data-key="${esc(e.key)}" data-act="pick" data-id="${esc(e.key)}" style="left:${x(e.at)}%;--d:${Math.round(Math.min(280, x(e.at) * 2.8))}ms" aria-label="${esc(label)}" data-tip="${esc(label)}"></button>`;
  },
  html() {
    const { start, end, now: t } = this.range();
    const x = (v) => ((v - start) / (end - start)) * 100;
    const events = this.events();
    const lanes = this.lanes(events);
    const days = [];
    const cursor = new Date(start * 1000);
    cursor.setHours(0, 0, 0, 0);
    while (cursor.getTime() / 1000 < end) {
      days.push(cursor.getTime() / 1000);
      cursor.setDate(cursor.getDate() + 1); // Local midnights, DST-safe.
    }
    const ticks = days.map((d, i) => {
      const next = days[i + 1] ?? end;
      const l = Math.max(0, x(d));
      const r = Math.min(100, x(next));
      return r - l < 2.5 ? '' : `<span class="hz-day ${dayKey(d) === dayKey(t) ? 'today' : ''}" style="left:${l}%;width:${r - l}%"><b>${weekday(d + 3600)}</b> ${monthDay(d + 3600).split(' ')[1]}</span>`;
    }).join('');
    const grid = days.filter((d) => d > start).map((d) => `<i style="left:${x(d)}%"></i>`).join('');
    const first = store.history.length ? Math.min(...store.history.map((h) => h.at)) : t;
    const unlogged = first > start + 3600
      ? `<span class="hz-unlogged" style="left:0;width:${x(first)}%"><span>${store.history.length ? `Not logged before ${when(first)}` : 'Sent alerts are logged from now on'}</span></span>`
      : '';
    const sources = Object.fromEntries(store.state.sources.map((s) => [s.id, s]));
    const laneHtml = lanes.map((lane) => {
      const meter = lane.meter && store.state.windows.find((w) => w.id === lane.meter);
      let band = '';
      let sub = lane.sub;
      if (meter) {
        sub = `${Math.round(100 - meter.usedPercent)}% left${meter.resetsAt ? ` · resets ${dayKey(meter.resetsAt) === dayKey(t) ? '' : `${weekday(meter.resetsAt)} `}${time(meter.resetsAt)}` : ''}`;
        if (meter.resetsAt && meter.usedPercent > 0) {
          const a = Math.max(0, x(meter.resetsAt - meter.durationMins * 60));
          const b = Math.min(100, x(meter.resetsAt));
          if (b > 0) band = `<span class="hz-band" style="left:${a}%;width:${b - a}%"><span class="hz-fill" style="transform:scaleX(${meter.usedPercent / 100})"></span></span>`;
        }
      }
      if (lane.id === 'outside') {
        band = ['announcements', 'resetbeacon'].map((id) => sources[id]).filter((s) => s && s.errorSince).map((s) => {
          const a = Math.max(0, x(s.errorSince));
          return `<span class="hz-outage" style="left:${a}%;width:${x(t) - a}%" title="${esc(s.name)} failing since ${esc(when(s.errorSince))}"></span>`;
        }).join('');
      }
      if (lane.id === 'banked') {
        const grants = Object.entries(store.state.banks || {}).flatMap(([p, b]) => b.grants.map((g, i) => ({ ...g, provider: p, n: i + 1 })));
        band = grants.filter((g) => g.expiresAt && g.expiresAt <= end).map((g) => `<span class="hz-expiry" style="left:${x(g.expiresAt)}%" title="${g.provider === 'codex' ? 'Codex' : 'Claude'} grant ${g.n} expires ${esc(when(g.expiresAt))}"></span>`).join('')
          + grants.filter((g) => g.expiresAt && g.expiresAt > end).slice(0, 1).map((g) => `<span class="hz-later" title="Expires ${esc(when(g.expiresAt))}">Grant ${g.n} · ${weekday(g.expiresAt)} ${monthDay(g.expiresAt)} →</span>`).join('');
      }
      return `<div class="hz-lane" data-key="lane-${lane.id}">
        <div class="hz-label"><b>${esc(lane.name)}</b><small>${esc(sub)}</small></div>
        <div class="hz-track">${band}${events.filter((e) => laneOf(e) === lane.id).map((e) => this.dot(e, x)).join('')}</div>
      </div>`;
    }).join('');
    const upcoming = events.filter((e) => e.kind === 'planned');
    let sel = events.find((e) => e.key === this.ui.sel);
    if (!sel) {
      sel = upcoming.find((e) => e.live) || events.filter((e) => e.kind === 'sent').sort((a, b) => b.at - a.at)[0];
      this.ui.sel = sel?.key || null;
    }
    const next = upcoming.filter((u) => u.live && u.deliverAt <= t + 2 * DAY);
    const q = store.draft.quietHours;
    return `
      <div class="hz ${this.ui.mounting ? 'hz-mounting' : ''}">
        <header class="hz-head">
          <div>
            <h1>Horizon</h1>
            <p class="muted">Seven days back, seven days ahead${dirty() ? ' · <b>previewing unsaved changes</b>' : ''}</p>
          </div>
          <div class="hz-quiet">
            ${sw(q.on, 'quiet-toggle', '', 'Quiet hours')}
            <span>Quiet hours</span>
            <input type="time" class="select" aria-label="Quiet from" value="${q.from}" data-act="quiet-time" data-which="from">
            <span class="muted">–</span>
            <input type="time" class="select" aria-label="Quiet until" value="${q.to}" data-act="quiet-time" data-which="to">
          </div>
        </header>
        <div class="hz-chart" role="group" aria-label="Notification timeline">
          <div class="hz-axis"><div class="hz-label"></div><div class="hz-track">${ticks}</div></div>
          <div class="hz-lanes">
            <div class="hz-grid"><div class="hz-label"></div><div class="hz-track">${grid}${unlogged}<span class="hz-now" style="left:${x(t)}%"><em>Now</em></span></div></div>
            ${laneHtml}
          </div>
          <div class="hz-legend"><span><i class="lg sent"></i>Sent</span><span><i class="lg planned"></i>Scheduled</span><span><i class="lg muted"></i>Muted by your rules</span><span><i class="lg held"></i>Held for quiet hours</span><span><i class="lg band"></i>Allowance used this window</span></div>
        </div>
        <div class="hz-bottom">
          <section class="hz-inspect" aria-live="polite">${sel ? this.inspect(sel) : '<p class="muted">Nothing logged or scheduled yet.</p>'}</section>
          <aside class="hz-next">
            <h3>Next 48 hours</h3>
            ${next.length ? next.map((u) => `<button type="button" class="hz-next-item fam-${u.rule} ${this.ui.sel === u.key ? 'sel' : ''}" data-key="n-${esc(u.key)}" data-act="pick" data-id="${esc(u.key)}">
              <span class="dot"></span><span><b class="num">${when(u.deliverAt)}</b>${u.holdUntil ? ' <small>held</small>' : ''}<br><span class="muted">${esc(u.title)}${u.threshold ? ` · ${SHORT[u.threshold]}` : ''}</span></span></button>`).join('')
            : '<p class="muted">Nothing scheduled. Resets you trigger by using an allowance still arrive.</p>'}
          </aside>
        </div>
      </div>`;
  },
  inspect(e) {
    const rule = e.rule && store.draft.rules[e.rule];
    const channels = Object.keys(e.channels || {}).map((c) => (c === 'ntfy' ? 'iPhone' : 'Mac')).join(' + ');
    const status = e.kind === 'sent'
      ? (e.mutedThen ? `Muted ${when(e.at)} by the rules at the time${e.live ? ' · your draft would send it' : ''}`
        : `Sent ${when(e.at)} · ${PNAME[e.priority] || ''} · ${e.live ? channels || 'delivered' : 'your draft mutes this'}`)
      : !e.live ? `Muted · would be due ${when(e.at)}`
        : e.holdUntil ? `Due ${when(e.at)} · held until ${when(e.holdUntil)}` : `Scheduled ${when(e.at)} · ${rel(e.at)}`;
    const note = e.rule === 'bank_expiry' && e.expiresAt ? `${SHORT[e.threshold]} before a grant expires ${when(e.expiresAt)}`
      : e.rule === 'reset' && e.usedPercent != null ? `${Math.round(100 - e.usedPercent)}% left now; resets on schedule` : '';
    return `
      <div class="hz-inspect-grid" data-key="ins-${esc(e.key)}">
        <div class="hz-preview fam-${e.rule || 'test'}">
          <span class="hz-status ${e.kind} ${e.live ? '' : 'muted'}">${esc(status)}</span>
          <div class="hz-notif"><b>${esc(e.title)}</b><p>${esc(e.message)}</p></div>
          ${note ? `<span class="knob-hint">${esc(note)}</span>` : ''}
          ${rule ? `<div class="hz-preview-actions"><button type="button" class="btn" data-act="send-test" data-rule="${e.rule}">Send a test like this</button></div>` : ''}
        </div>
        ${rule ? `
        <div class="hz-rule fam-${e.rule}">
          <div class="hz-rule-head"><span class="dot"></span><b>${esc(ruleName(e.rule))}</b>${sw(rule.on, 'rule-toggle', `data-rule="${e.rule}"`, `${ruleName(e.rule)} enabled`)}</div>
          <div class="knobs ${rule.on ? '' : 'is-off'}">
            <div class="knob"><span class="knob-label">Priority</span>${prioritySeg(e.rule, rule.priority)}</div>
            <div class="knob"><span class="knob-label">Deliver to</span>${channelToggles(e.rule, rule)}</div>
            ${knobs(e.rule, rule)}
          </div>
          <a class="hz-more" href="/settings#rule-${e.rule}" data-nav="/settings#rule-${e.rule}">All settings for this rule →</a>
        </div>` : '<div class="hz-rule"><p class="muted">Sent by hand with Send test.</p></div>'}
      </div>`;
  },
  act(act, el) {
    if (act === 'pick') { this.ui.sel = el.dataset.id; return true; }
    return false;
  },
  // First render staggers the dots in; later renders leave them still.
  enter(rerender) {
    this.ui.mounting = true;
    clearTimeout(this.mountTimer);
    this.mountTimer = setTimeout(() => { this.ui.mounting = false; rerender(); }, 700);
  },
  mount(root) {
    const tip = document.createElement('div');
    tip.className = 'hz-tip';
    tip.setAttribute('aria-hidden', 'true');
    document.body.appendChild(tip);
    const show = (e) => {
      const dot = e.target.closest?.('.hz-dot');
      if (!dot) return;
      const box = dot.getBoundingClientRect();
      tip.textContent = dot.dataset.tip;
      tip.style.left = `${box.left + box.width / 2}px`;
      tip.style.top = `${box.top - 8}px`;
      tip.dataset.show = '';
    };
    const hide = (e) => { if (e.target.closest?.('.hz-dot')) delete tip.dataset.show; };
    const away = () => delete tip.dataset.show;
    root.addEventListener('pointerover', show);
    root.addEventListener('pointerout', hide);
    root.addEventListener('focusin', show);
    root.addEventListener('focusout', hide);
    window.addEventListener('scroll', away, { passive: true });
    return () => {
      tip.remove();
      root.removeEventListener('pointerover', show);
      root.removeEventListener('pointerout', hide);
      root.removeEventListener('focusin', show);
      root.removeEventListener('focusout', hide);
      window.removeEventListener('scroll', away);
    };
  },
};
