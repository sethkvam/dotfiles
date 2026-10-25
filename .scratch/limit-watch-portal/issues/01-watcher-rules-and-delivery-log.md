# 01: Configurable rules, one filter, quiet hours and a sent-alert log

Category: enhancement
Status: ready-for-agent
State: closed
Resolved: 2026-10-25
Created: 2026-10-25

## Scope

Watcher changes from [the spec](../spec.md) decisions 1-6, plus the health
title fix ("Announcements limit monitoring needs attention").

## Acceptance criteria

- [x] `rules.json` v1 validated; 0600 and no symlink required; missing file is
      today's behavior; invalid file falls back to defaults and reports it.
- [x] Every queued event is tagged; `would_send(event, rules)` is the only filter.
- [x] Quiet hours hold non-urgent events with `holdUntil`, release after the end,
      let urgent through, and handle the Nov 1 DST change.
- [x] `publish_ntfy` receives the rule's priority.
- [x] `delivered.jsonl` (0600) records sent and muted events and rotates.
- [x] `upcoming(state, rules, now)` returns future reminders and resets.
- [x] Existing regression tests pass unchanged.

## Validation — 2026-10-25

- `python3 -B -W error::ResourceWarning _scripts/test-codex-limit-watch.py`:
  84 passed in 3.7s (55 existing tests unchanged; 29 new). New coverage: rules
  validation, 0600/symlink checks, missing-file defaults, invalid-file fallback,
  revision conflicts, `would_send`, quiet-hours hold and release including urgent
  alerts and the Nov 1 DST change, rule priority reaching ntfy, sent/muted log
  records and rotation, `upcoming()`, and replay parity with unchanged rules.
- Modules import and run under macOS Python 3.9.6, which the LaunchAgent PATH
  resolves.
