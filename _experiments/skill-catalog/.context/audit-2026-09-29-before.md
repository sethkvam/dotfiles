# Skill cabinet technical design audit

Audited September 29, 2026, using the local application at
`http://127.0.0.1:4317/` and the installed `$design-audit` rubric.
Scope: collections, search, skill details, working sets, group and profile
dialogs, and activation previews. This audit adds a report and screenshots;
it leaves the UI and agent configuration unchanged.

## Executive summary

**14/20 — Good: address weak dimensions.** The collection, working-set, and
detail hierarchy suits a local utility. The application is lean and responds
quickly at the current catalog size. A focused accessibility pass should
precede broader use; the evidence does not justify a redesign or a rendering
framework.

Eight findings: **0 P0, 3 P1, 5 P2, 0 P3**. The three priorities are:

1. Raise secondary-text contrast across the interface.
2. Preserve keyboard focus when opening a skill.
3. Show form errors inside the active modal, beside the relevant input.

Then address small touch targets, text enlargement, dialog names, selected
filter states, and incomplete color tokens. Keep the experiment's
save-and-preview activation model throughout these changes.

## Audit health score

| Dimension | Score | Main evidence |
|---|---:|---|
| Accessibility | 2/4 | Contrast failures, lost focus, and modal error handling |
| Performance | 4/4 | About 41 KB of static frontend assets; measured search handlers under 5 ms |
| Theming | 2/4 | Useful palette variables, but many literal surface colors and a light-only palette |
| Responsive design | 2/4 | Default narrow layouts fit; controls are small and enlarged text overflows |
| Anti-patterns | 4/4 | Purposeful utility hierarchy; no ornamental pattern cluster |
| **Total** | **14/20** | **Good — address weak dimensions** |

These are scores for the inspected experiment, not WCAG certification or
proof of performance on other devices.

## P1 findings

### A1. Secondary text falls below normal-text contrast requirements

- **Location:** shared muted color in [style.css:4](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/style.css:4), profile note at [style.css:272](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/style.css:272), descriptions at [style.css:389](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/style.css:389), and provenance at [style.css:405](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/style.css:405).
- **Category:** Accessibility.
- **Evidence:** axe-core 4.13.0 reported 42 affected text nodes under its `color-contrast` rule on the starter/detail screen. Computed foreground/background measurements include 3.69:1 for the 11 px profile note, 3.52:1 for selected-row descriptions and provenance, and 3.71:1 for the 10 px sidebar section label. Muted text on white is about 4.08:1. Scoped dialog checks also found helper-text contrast in the profile dialog and seven affected nodes in the preview dialog.
- **Impact:** descriptions, update metadata, and preview guidance are difficult to read for people with reduced vision. These are ordinary small text, subject to the [WCAG AA 4.5:1 minimum](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html).
- **Recommendation:** darken the shared muted token until it passes on white, pale-green surfaces, and selected-row surfaces. Check each background separately; increasing text by a few pixels alone will not qualify it as large text. Keep the current hierarchy through weight and spacing.
- **Suggested skill:** focused implementation followed by `$design-audit` to rerun contrast checks; `$design-polish` for the resulting type hierarchy.

### A2. Opening a skill removes the focused keyboard control

- **Location:** list replacement at [app.js:186](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/app.js:186) and `showDetail()` calling `renderList()` at [app.js:254](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/app.js:254).
- **Category:** Accessibility.
- **Evidence:** focus a `.skill-link`, then press Enter. The detail panel opens, but `document.activeElement` becomes `BODY`. This occurred on two repetitions. Rebuilding the list removes the focused button.
- **Impact:** a keyboard user loses their position after the primary reading action and must traverse controls again. Scrolling to details on a narrow layout does not itself move keyboard focus.
- **Recommendation:** update the open-row state without replacing the focused node, or restore focus by stable skill ID after rendering. On the stacked layout, intentionally focus the detail heading and make “Back to collection” restore the originating row. Verify Enter, Tab, and the return action together.
- **Suggested skill:** focused implementation followed by `$design-audit` to verify the keyboard flow.

### A3. Server validation errors appear outside the active modal

- **Location:** global status at [index.html:137](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/index.html:137), shared error handling at [app.js:40](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/app.js:40), and profile submission at [app.js:326](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/app.js:326).
- **Category:** Accessibility.
- **Evidence:** submit a project-scoped profile with an absolute directory that does not exist. The server correctly returns 400 and “Project must be an existing absolute directory.” The dialog remains open, while that message is placed in the global toast outside it. There is no inline error in the form. A temporary focusability probe confirmed that focus cannot move to the outside status while the native modal is active; the probe was removed. No profile was created.
- **Impact:** the form supplies no persistent, local explanation of why submission failed. The toast is outside the modal interaction context and disappears after 12 seconds. Native modal dialogs make the rest of the document inert; see the [native dialog documentation](https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Elements/dialog).
- **Recommendation:** render a persistent error inside the form. Associate the directory error with its input using `aria-describedby` and `aria-invalid`, and clear it when corrected. Use a local alert for submission failures. Keep the global toast for successful background actions.
- **Suggested skill:** focused implementation followed by `$design-audit` to verify the invalid-project flow; `$design-polish` for other form states.

## P2 findings

### R1. Narrow layouts have small controls and very small metadata text

- **Location:** checkbox sizing at [style.css:61](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/style.css:61) and mobile rules at [style.css:818](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/style.css:818), [style.css:850](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/style.css:850), and [style.css:866](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/style.css:866).
- **Category:** Responsive / Accessibility.
- **Evidence:** at 320 and 390 CSS px, 27 visible button/input/select targets were below the audit rubric's 44×44 px comfort benchmark. Examples: the create-group button was approximately 19×29 px, collection buttons 29 px high, batch buttons 23 px high, and skill checkboxes 17×17 px without a larger label hit area. Mobile descriptions and provenance are 10 px; list headings are 8 px.
- **Impact:** selecting individual skills and groups requires precise tapping; small provenance text compounds the contrast problem.
- **Recommendation:** give touch layouts a 44 px target height, expand the create-group control, and wrap each skill checkbox in a clickable label with a larger hit area. Increase mobile descriptive and metadata text while preserving the desktop's useful density.
- **Suggested skill:** `$design-polish` for control sizing and mobile readability, then `$design-audit` for measurement.

The 44 px value comes from this skill's comfort rubric. It is not an automatic
WCAG AA failure: [WCAG 2.2 target size minimum](https://www.w3.org/WAI/WCAG22/Understanding/target-size-minimum.html)
uses 24 CSS px with spacing and other exceptions. No formal target-size
conformance result is claimed here.

### R2. Enlarged text pushes the Preview action beyond the narrow view

- **Location:** non-wrapping action row at [style.css:257](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/style.css:257), with narrow button sizing at [style.css:854](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/style.css:854).
- **Category:** Responsive / Accessibility.
- **Evidence:** in an isolated 390 px layout, doubling each element's original computed font size increased document width to 429 px. The Preview button extended to x=428.5 px. Default text at 320, 390, 768, and 1024 px did not produce whole-document horizontal overflow. A separate long-profile-name case at 320 px also fit.
- **Impact:** users who enlarge text must scroll horizontally to reach the main preview action.
- **Recommendation:** wrap or stack `.profile-actions` on narrow layouts and let buttons grow vertically. Use relative type sizes and verify the corrected flow with actual 200% browser zoom and text enlargement. The [WCAG resize-text guidance](https://www.w3.org/WAI/WCAG22/Understanding/resize-text.html) explains the intended preservation of content and functionality.
- **Suggested skill:** `$design-polish` for the narrow action layout, then `$design-audit` for reflow checks.

This was a text-size stress simulation, not native browser zoom. It identifies
a concrete overflow risk without claiming a completed zoom conformance test.

### A4. Dialog titles are not explicitly connected to their dialogs

- **Location:** [index.html:138](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/index.html:138), [index.html:179](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/index.html:179), and [index.html:206](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/index.html:206).
- **Category:** Accessibility.
- **Evidence:** all three native dialogs have visible headings but no `aria-labelledby`, `aria-label`, or `title`. Group and preview headings already have IDs. This is a manual DOM finding; no screen-reader announcement was measured.
- **Impact:** the dialog lacks an explicit accessible name identifying the current task.
- **Recommendation:** link each dialog to its heading using `aria-labelledby`; add an ID to the profile heading. Retain the working native Escape behavior and focus restoration. See the [WAI dialog pattern](https://www.w3.org/WAI/ARIA/apg/patterns/dialog-modal/).
- **Suggested skill:** focused implementation followed by `$design-audit` and a manual VoiceOver check.

The installed axe `aria-dialog-name` rule selects explicit
`[role="dialog"]` and `[role="alertdialog"]`. It did not flag these native
`<dialog>` elements, so its silence does not resolve this manual finding.

### A5. Selected collections and groups expose only a visual state

- **Location:** generated group buttons at [app.js:108](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/app.js:108) and state updates at [app.js:148](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/app.js:148).
- **Category:** Accessibility.
- **Evidence:** selecting “Five starter skills” adds the `.active` class, but the button has neither `aria-pressed` nor another programmatic selected-state attribute. The same pattern is used for the top-level collection filters.
- **Impact:** assistive technology receives the button name but no indication of the current filter.
- **Recommendation:** keep these controls as buttons and synchronize `aria-pressed` with their active state in both initial generation and `renderNav()`. Check transitions between a collection and a group, not only initial markup.
- **Suggested skill:** focused implementation followed by `$design-audit` to verify state changes.

### T1. Surface and state colors are only partially tokenized

- **Location:** palette and forced light color scheme at [style.css:2](/Users/kvams/.dotfiles/_experiments/skill-catalog/static/style.css:2), plus literal profile, row, and dialog surface colors throughout the stylesheet.
- **Category:** Theming.
- **Evidence:** seven palette variables and 58 variable uses coexist with 37 literal-color occurrences representing 27 distinct literal colors. Under dark OS preference emulation, `prefers-color-scheme: dark` matched, but the application retained `color-scheme: light` and its pale background. There is no theme switch or dark palette.
- **Impact:** coordinated contrast changes require editing scattered surface values. Users who prefer a dark interface receive the light-only design.
- **Recommendation:** finish a small set of semantic surface, selected-state, border, and text tokens while fixing A1. Make light-only behavior an explicit experiment decision, or add one OS-driven dark palette if desired. This finding does not call for a theme framework or make dark-mode support a release gate.
- **Suggested skill:** `$design-polish` for consistent tokens and palette states; `$design-audit` after any palette change.

## Performance evidence

No actionable performance issue was found at the current size. Keep the
existing plain frontend unless measurement establishes a need for more.

| Measurement | Observed result | Boundary |
|---|---:|---|
| HTML + CSS + JavaScript | 41,167 bytes | Local uncompressed files; approximately 40.2 KiB |
| Initial catalog response | 297,804 bytes, 2.9 ms | One localhost sample |
| First contentful paint | 212 ms | One host sample; not a device/network benchmark |
| Search `swift` / 25 rows | 0.9 ms | Synchronous handler and DOM update |
| Search `design` / 41 rows | 0.7 ms | Synchronous handler and DOM update |
| Search `mattpocock` / 38 rows | 0.9 ms | Synchronous handler and DOM update |
| Empty search / 319 rows | 4.3 ms | Synchronous handler and DOM update |
| Search `test` / 29 rows | 0.9 ms | Synchronous handler and DOM update |

The full collection contained 4,268 DOM elements. Search timings exclude
subsequent paint and composition. There are no image assets, external frontend
requests, or animated transitions to optimize. The bounded 3 px modal backdrop
blur is not evidence of an expensive-animation problem. No layout-thrashing
pattern was found in the inspected interaction code. List replacement matters
for keyboard focus (A2), even though it was fast in these samples.

## Anti-pattern verdict

**Pass.** The sidebar, collection list, and detail pane communicate the tool's
purpose directly. There is no cluster of gradient text, purple-to-blue
gradients, ornamental card grids, hero metrics, nested cards, or bouncing
motion. The system sans-serif and utility monospace have distinct purposes.
Small uppercase section labels are not all-caps body copy.

Gray text on pale green does cause a measured readability problem, recorded
once as A1. A dialog backdrop alone is not sufficient evidence of a
glassmorphism aesthetic. With no animation, the absence of reduced-motion
rules is not a defect.

The referenced `design-craft` anti-pattern resource was unavailable in the
installed skills. This verdict uses the explicit checklist in `$design-audit`,
rather than an invented reference or an inferred brand standard.

## Systemic patterns

- One muted token spreads the same contrast problem through labels, metadata, descriptions, and previews. Fix and verify the shared token across backgrounds before changing individual components.
- Replacing list markup discards interaction state. Preserve focused controls independently of visual selection.
- Global toast handling does not account for native modal boundaries. Give forms ownership of their own failure state.
- Narrow breakpoints shrink controls and text to preserve density. Allow stacking and scrolling within collections while keeping important controls comfortably usable.
- Palette tokens cover text and accents better than surfaces. A small semantic palette can improve consistency without adding infrastructure.

## Positive findings to preserve

- The save-and-preview distinction is clear; an activation preview is separate from applying agent changes.
- Collections, groups, and working sets have separate roles in the interface.
- Provenance identifies undeclared versions and unverified session loading instead of fabricating certainty.
- Native buttons, inputs, labels, and landmarks provide a useful accessibility foundation; the primary green button's contrast measured approximately 7.54:1.
- Visible focus styling exists. The profile modal closes with Escape and restores focus to “New profile.”
- Default layouts fit the measured narrow widths, and long profile text did not cause whole-document overflow in the tested case.
- The small local frontend has no dependency or external-asset burden.

## Evidence and limits

The audit used the T3 collaborative browser, live computed styles and DOM
measurements, keyboard interaction, a rejected profile submission, source
inspection, and ephemeral axe-core 4.13.0 injection. No application dependency
was added. Axe ran WCAG A/AA tags through 2.2 and best-practice checks. The
starter/detail run had 32 passing rules; one ARIA and six contrast nodes
requiring manual review were not counted as confirmed violations.

The browser reported a 1536×960 CSS viewport while its preview setting and
saved captures were 1280×800. Because browser resizing timed out, narrow-layout
checks used isolated same-origin frames loading the actual HTML, styles, and
scripts at 320, 390, 768, and 1024 CSS px. These checks establish reflow evidence;
they do not establish touch-device behavior. Saved preview captures are soft,
so numerical findings come from the live DOM rather than image pixels.

No VoiceOver session, physical-phone test, native 200% zoom test, or slow-device
performance benchmark was completed. No `.context/PRODUCT.md` or
`.context/DESIGN.md` was present at the app or repository root. The invalid
profile test was rejected before a write. Audit frames and form probes were
removed; appearance was restored to the system preference.

Saved browser captures:

- [Starter collection and skill details](audit-assets-2026-09-29/starter-detail.png)
- [390 px frame with doubled text size](audit-assets-2026-09-29/text-scaling-390.png)
- [Rejected project profile; error remains outside the modal](audit-assets-2026-09-29/invalid-project-form.png)

## Recommended next pass

1. Implement A1–A3 first: contrast, focus preservation, and local form errors.
2. Complete the remaining accessibility and narrow-layout fixes, then run `$design-polish` for control sizing, type, and consistent palette tokens.
3. Rerun `$design-audit`; add manual VoiceOver and native 200% zoom verification for the repaired flows.

These changes can be handled individually or in one focused pass.
