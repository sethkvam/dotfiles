# 02: Portal server and API

Category: enhancement
Status: ready-for-agent
State: closed
Resolved: 2026-10-25
Created: 2026-10-25

## Scope

`codex-limit-watch serve` per [the spec](../spec.md) decisions 7 and 9.

## Acceptance criteria

- [x] GET `/api/state`, `/api/history?days=7`, `/api/upcoming`, `/api/rules`.
- [x] PUT `/api/rules` with revision check (409 when stale), writes 0600.
- [x] POST `/api/preview` replays the log and `upcoming()` through draft rules.
- [x] POST `/api/test?rule=` is rate-limited (429 with Retry-After).
- [x] Foreign Origin and foreign Host get 403; proxied requests need the
      configured Tailscale login.
- [x] The ntfy topic and token appear in no response or log.

## Validation — 2026-10-25

- API tests in the suite: foreign Origin, foreign Host, missing or wrong
  Tailscale login, missing write header and wrong content type all return 403;
  a stale revision returns 409; an invalid priority returns 400; the second test
  send within 10 s returns 429 with Retry-After; preview counts equal
  `would_send` over the log; the topic appears in no response.
- Dev server on a copy of the live state: `POST /api/preview` with live rules
  returned sentActual 10 = wouldSend 10 for the seeded dev log.
