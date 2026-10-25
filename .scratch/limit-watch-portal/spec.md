# Limit-watch notification portal

Date: 2026-10-25
Scope: configurable notification rules for `codex-limit-watch`, a durable
sent-alert log, and a private web portal (Horizon, Settings, Pocket).

## Source material

- `STOWED/codex-limit-watch/.local/lib/codex-limit-watch/codex_limit_watch.py`:
  every `enqueue()` call site is a rule. Before this change every alert was
  published at ntfy priority `high`, thresholds were constants, and delivered
  events were deleted from `pending`, so no history existed.
- Live `~/.local/state/codex-limit-watch/state.json` (2026-10-25 08:22 PDT):
  two Codex banked resets, Claude bank unknown, changelog source failing since
  Fri 22:56, three distinct Codex weekly reset-time announcements in one window.
- Live `watch.log`: 16,563 lines; 14,032 are `claude: HTTP 429`.
- Design exploration: `_prototypes/ntfy-portal/` (removed after the port). The
  owner chose Horizon for desktop, Switchboard as its settings screen, and
  Pocket for phones.

## Rules

| ID | Source call | Settings beyond on, priority, channels |
| --- | --- | --- |
| `reset` | reset transition | windows: `codex.weekly`, `codex.five_hour`, `claude.weekly`, `claude.five_hour` |
| `timing` | `check_reset_timing` | `minShiftSeconds`: 0, 3600, 21600 or 86400 |
| `bank_available` | banked count increase | none |
| `bank_expiry` | `check_reset_bank` | `thresholds`: subset of the seven reminder offsets |
| `news` | `check_announcements` | none |
| `forecast` | `check_reset_forecast` | `percent` 50-95 step 5, `cooldownHours` 24, 48 or 72 |
| `health` | `record_source_error` | `afterMinutes` 5, 15, 30 or 60 |

Manual sends (`test-notification`, `send-current`, portal tests) bypass rules.

## Decisions

1. **Config file.** `~/.config/codex-limit-watch/rules.json`, schema `version: 1`,
   integer `revision`, `rules`, global `channels` (pause switches) and
   `quietHours`. Private local file: mode 0600 or stricter, no symlink. A
   missing file is today's behavior: every rule on, priority 4 (`high`), both
   channels, every window and threshold, 80%/48 h forecast, 15-minute health
   delay. An invalid file never silences alerts: the watcher uses the defaults
   and reports `rules.json invalid` in `lastError`.
2. **ntfy approval stays separate.** `ntfy.json` `enabled` remains the explicit
   privacy approval. The portal's iPhone switch pauses delivery in `rules.json`;
   it never edits `ntfy.json`, and the topic and token never leave the watcher.
3. **One filter.** Each queued event carries `rule` plus `window`, `threshold`,
   `shift` or `percent`. `would_send(event, rules)` is pure and is the only
   filter: delivery uses it, and the portal's previews replay it.
4. **Muted events are logged, not delivered.** Delivery appends a line per
   finished event to `delivered.jsonl`: `sent` with per-channel success times,
   or `muted` when rules or channels exclude it. Previews replay both, so the
   portal can say what looser rules would have sent.
5. **Quiet hours hold locally.** Inside quiet hours a non-urgent event stays
   queued with `holdUntil` (the next local end time, DST-aware through
   `time.mktime`). Urgent (priority 5) breaks through unless disabled. Holding
   in the watcher keeps per-channel receipts and retries intact and covers macOS.
6. **`upcoming(state, rules, now)`** derives future alerts from saved state:
   unsent expiry thresholds per known grant, and scheduled resets for windows
   that have usage. Each carries `wouldSend`, `holdUntil` and `deliverAt`.
7. **Server.** `codex-limit-watch serve` runs a `ThreadingHTTPServer` on
   127.0.0.1:8779 from LaunchAgent `com.kvams.codex-limit-watch.web`. Proxy
   origins and the Tailscale login live in local `~/.config/codex-limit-watch/
   portal.json` (0600, untracked), mirroring Later: proxied requests need the
   exact `.ts.net` Host and `Tailscale-User-Login`; any other Origin gets 403;
   writes also need JSON and `X-Limit-Watch: 1`.
8. **Screens.** Desktop `/` is Horizon, `/settings` is Settings. Phones (width
   700 px or less) get Pocket at `/`. Desktop edits share one draft with a save
   bar on both screens, and Horizon previews the draft through `/api/preview`.
   Pocket saves on sheet **Done** and on preset taps, with Undo.
9. **Optimistic concurrency.** `PUT /api/rules` must name the current revision;
   a stale revision gets 409 and the client reloads.

## Out of scope

Editing `ntfy.json`, new sources, push providers other than ntfy, and any
change to how meters are read.
