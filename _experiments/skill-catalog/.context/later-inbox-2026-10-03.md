# Later consideration inbox verification

Date: 2026-10-03
Branch: `codex/skill-cabinet-later-inbox`
Original base: `075d63f1` (phone access changes published to master)

## Automated checks

```sh
bun test _experiments/skill-catalog/catalog.test.ts _experiments/skill-catalog/later.test.ts
```

Bun 1.4.2: **29 passed, 0 failed, 206 assertions, 3.20 seconds**. The eight new
Later tests use a disposable same-user Unix socket and temporary database/home.
They cover exact category membership, latest resend/date conversion, private-field
exclusion, socket permissions and transport limits, account/library isolation,
idempotent import, stale/expired/replayed previews, review conflicts, confirmed
local-file association, and schema 2-to-3 persistence. Fixture Later state and
host-settings bytes remain unchanged. Candidate IDs are rejected by profiles.
The existing Apply/Undo regression suite passes unchanged except its expected
schema version.

`node --check` passed for the browser script. The repository Mermaid validator
rendered the updated overview successfully. Unix socket and browser checks required
host-capable execution after the sandbox prevented socket binding/browser launch.

## Browser checks

The disposable server runs with:

```sh
bun _experiments/skill-catalog/fixtures/serve.ts
```

It prints its synthetic library path and serves `http://127.0.0.1:4318/consideration`.
It never connects to the owner's Later library. Ctrl-C removes its temporary data.
The T3 preview host became unavailable during resizing; the already-installed
Playwright CLI/Chromium completed the check in about nine minutes.

Verified through UI actions:

- Empty setup, category inspection/selection, two-link preview and import.
- Saved dismissal notes after reload. Repeat imports begin with existing links
  unchecked; selecting them refreshes details without changing reviews or notes.
- Adoption refuses an unchecked confirmation. A confirmed available local fixture
  definition moves the candidate into **Review history**, outside **Not installed**.
- Temporarily unavailable synthetic socket shows a retry message and preserves
  the existing candidate cards and notes.
- Collection and consideration navigation keep candidate and local-skill counts
  separate. Exact-item links include the selected category and encoded exact URL.
- Light/dark theme and narrow review dialog; note fields remain 16px and the
  collection navigation link has a 44px touch target.

| Viewport | Document width | Result |
| --- | --- | --- |
| 320 × 568 | 320 | No horizontal overflow; review dialog fits and scrolls |
| 390 × 844 | 390 | Setup, import, reviews, and both themes usable |
| 844 × 390 | 844 | Landscape layout fits |
| 1280 × 800 | 1280 | Desktop cards and connection controls fit |

The check found and fixed a long source-selector label widening the phone page.
Expected failed HTTP requests were the deliberate confirmation/socket-error cases;
the browser also requested an unprovided favicon. No script error was observed.
Local screenshots are in ignored `output/playwright/later-*.png`.

## Boundaries

No personal Later items were fetched, linked pages opened, skills installed, model
calls made, or host activation settings changed. Deep-link construction and Later
source compatibility were checked; opening a real item remains owner acceptance.
Desktop Chromium viewport checks do not prove iPhone Safari keyboard behavior,
safe-area rendering, VoiceOver, or Home Screen use. The existing live cabinet
process still serves the published master version; the feature is in its isolated
worktree. A reciprocal navigation link in Later and scheduled imports are deferred.
