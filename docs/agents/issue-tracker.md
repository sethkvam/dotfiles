# Issue tracker: Local Markdown

Issues and specs for this repo live as markdown files in `.scratch/`.

## Conventions

- One feature per directory: `.scratch/<feature-slug>/`
- The spec is `.scratch/<feature-slug>/spec.md`
- Implementation issues are one file per ticket at `.scratch/<feature-slug>/issues/<NN>-<slug>.md`, numbered from `01`, never a single combined tickets file
- Triage state is recorded as a `Status:` line near the top of each issue file (see `triage-labels.md` for the role strings)
- Comments and conversation history append to the bottom of the file under a `## Comments` heading

## Browsing and triage

`make tracker` serves a local view at http://127.0.0.1:8765/, opens it in a new
browser window, lists every issue, and applies triage edits to these files. See
[`_scripts/tracker/README.md`](../../_scripts/tracker/README.md).

## When a skill says "publish to the issue tracker"

Create a new file under `.scratch/<feature-slug>/` (creating the directory if needed).

## When a skill says "fetch the relevant ticket"

Read the file at the referenced path. The user will normally pass the path or the issue number directly.

## Lifecycle and migration

- Ordinary issues carry `Category: bug|enhancement`, one canonical `Status:`, and
  `State: open|closed` near the top. Triage selects open issues only; closing an
  issue records its resolution without replacing its triage role.
- Issue files are canonical. Feature READMEs are navigation, not duplicate status
  ledgers. Keep progress checkboxes in the issue's acceptance criteria.
- Preserve source IDs, original status/labels, dates, complete scope, and comments
  when importing. Imported open work without a canonical role starts at
  `needs-triage`; migration does not certify it as ready or completed.
- Keep standing decisions in the feature's `spec.md`. Optional work stays marked
  optional. Repeatable operator checklists are reference instructions; related
  repository work links to them from issue acceptance criteria.
- Resolve imported `GH#N` through `.scratch/migration.md`. Bare local issue
  numbers require a feature path when ambiguous.
- GitHub Issues is the retired tracker for `sethkvam/dotfiles`; use it as source
  history after migration. Pull requests remain on GitHub.
- Other repositories are outside this tracker's scope.

## Wayfinding operations

Used by `/wayfinder`. The **map** is a file with one **child** file per ticket.

- **Map**: `.scratch/<effort>/map.md` (the Notes / Decisions-so-far / Fog body).
- **Child ticket**: `.scratch/<effort>/issues/NN-<slug>.md`, numbered from `01`, with the question in the body. A `Type:` line records the ticket type (`research`/`prototype`/`grilling`/`task`); a `Status:` line records `claimed`/`resolved`.
- **Blocking**: a `Blocked by: NN, NN` line near the top. A ticket is unblocked when every file it lists is `resolved`.
- **Frontier**: scan `.scratch/<effort>/issues/` for files that are open, unblocked, and unclaimed; first by number wins.
- **Claim**: set `Status: claimed` and save before any work.
- **Resolve**: append the answer under an `## Answer` heading, set `Status: resolved`, then append a context pointer (gist + link) to the map's Decisions-so-far in `map.md`.
