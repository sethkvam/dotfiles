# 03: Horizon, Settings and Pocket screens

Category: enhancement
Status: ready-for-agent
State: closed
Resolved: 2026-10-25
Created: 2026-10-25

## Scope

Port the chosen prototype screens onto live API data, per [the spec](../spec.md)
decision 8. Keep the skill-cabinet tokens, motion timings and easing curves.

## Acceptance criteria

- [x] Desktop `/` Horizon and `/settings` Settings share one draft and save bar.
- [x] Phones get Pocket at `/`; sheet Done and presets save, with Undo.
- [x] Preset and preview counts come from `/api/preview`, not browser logic.
- [x] 1280×800, 390×844 and 320×568: no horizontal overflow, phone inputs at
      least 16px, no console errors.
- [x] `_prototypes/` deleted after the port.

## Validation — 2026-10-25

- T3 preview browser (Chromium) through a dev-only proxy that injected an error
  recorder before page scripts: Horizon and Settings at 1280×800, Pocket at
  390×844 and 320×568. No horizontal overflow, no console errors, no CSP
  violations; every phone field, including the timing, forecast and health
  sheets, computes to 16px. Pass took 5.1s.
- Interactions: a Horizon edit raised the save bar, dimmed past alerts the draft
  would mute and previewed upcoming ones; the draft carried to Settings; ⌘S saved
  revision 1. Pocket list switches saved with a working Undo; sheet edits saved on
  close; Essential and Balanced presets saved and were recognized afterwards.
  The Balanced count shown (7/wk) equaled `/api/preview` `would_send` (7).
- The prototype folder was removed after the port.
