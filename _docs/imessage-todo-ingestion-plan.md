> Historical plan for the legacy remote importer. Its exclusions of a browser app
> and approved-content retention are superseded by the implemented
> [SQLite inbox plan](imessage-todo-sqlite-app-plan.md). The selected-conversation,
> explicit-approval, and pending/dismissed privacy boundaries remain in force.

# iMessage Todo Ingestion

Status: GitHub support was implemented on 2026-08-11. Linear support was added
on 2026-08-23 with synthetic GraphQL fixture coverage. Personal-Mac Messages
access and live creation in either destination still require the operator smoke
test in [`imessage-todo-ingestion.md`](imessage-todo-ingestion.md).

## Goal

Review selected messages sent to or from the owner on the personal MacBook and
create durable issues in either the private `sethkvam/todo` repository or one
configured Linear personal-inbox team. Message content must remain local until
the owner explicitly approves a candidate.

The first review covers a fixed two-calendar-month history window. Later reviews
add newly arrived messages incrementally while preserving unresolved candidates.

## Boundaries

Version 1 is:

- manual and on demand
- limited to explicitly selected self-conversations
- reviewed through a local `fzf` picker
- one-way from Messages to one configured issue destination
- authenticated through the existing GitHub CLI session or a runtime-only,
  team-scoped Linear API key

GitHub remains the engineering issue authority. Linear is an optional personal
inbox; promotion from Linear to a repository issue is manual, with no automatic
GitHub-Linear synchronization.

Version 1 does not add a background job, local web server, native Mac app,
write-enforcing Codex hook, generic webpage metadata fetcher, attachment
importer, or second copy of message content. The picker may make a bounded,
best-effort request to X's public oEmbed endpoint for a recognized public Post
URL; arbitrary links are never fetched.

## Candidate Model

At setup, the owner selects one or more exact Messages conversations. On the
first run, the importer saves a fixed start date two calendar months before the
setup date in the Mac's local timezone.

Every nonempty message in those conversations is eligible for local review:

- A message beginning with `todo:`, `add todo:`, `explore:`, `add explore:`,
  `implement:`, or `add implement:` becomes one whole-message candidate. Prefix
  recognition is case-insensitive after trimming leading whitespace.
- Each HTTP or HTTPS link in any other message becomes an independent link
  candidate.
- An unprefixed message without a link becomes one whole-message candidate.
- Attachments, reactions, edits without readable current text, and unsupported
  message payloads are not silently ignored; the review reports their counts.

Multiple occurrences of the exact same URL in the current review inventory are
represented by one link candidate. The picker shows the occurrence count and
uses the newest non-URL note. No query-string, fragment, redirect, or tracking
parameter normalization is performed in version 1.

An explicit prefix takes precedence over link splitting. For example, one
`todo:` message containing three URLs remains one todo candidate.

## Local Review

Run the workflow from a terminal that has Full Disk Access:

```text
imessage-todo setup
imessage-todo review
```

Running `imessage-todo` without arguments is equivalent to
`imessage-todo review`. `setup` uses `fzf` multi-select to choose exact source
conversations. `review` shows candidates newest first with sanitized local row
text. Raw message text is never interpolated into shell commands; subprocesses
receive opaque candidate identifiers and data through standard input or
mode-0600 temporary files.

The picker restores the most recently selected row after staging an action and
uses text plus color for Pending, Create, and Dismiss. With `NO_COLOR` set, the
same uppercase text states remain and no ANSI styling is emitted. A link preview
pane fetches the visible body and attribution for recognized public X Post URLs
from `https://publish.x.com/oembed`; it sends only the canonical public Post URL,
uses no authentication or cookies, rejects redirects, and treats every failure
as non-fatal. Other hosts are displayed but never requested.

Review is a loop with three outcomes:

- `Tab` selects one or more candidates.
- `Enter` stages the selection for **Create**.
- `Ctrl-X` stages the selection for **Dismiss**.
- `Esc` leaves all remaining candidates **Pending** and opens the final summary.

Nothing is written to local state or the destination while browsing. The
summary lists the staged creates and dismissals, permits changing the workflow label to
`inbox`, `explore`, or `implement`, and permits adding the optional
`work-related`, `shopping-action`, and `non-tech` labels. It requires one
explicit confirmation. Canceling the summary leaves every candidate unchanged.

Suggested labels are:

- `explore` for link candidates and explicit explore prefixes
- `implement` for explicit implement prefixes
- `inbox` for explicit todo prefixes and unprefixed text messages

The optional labels are selected only in the final summary. They do not expand
prefix recognition or replace the required workflow label. Approved failures
retain both the workflow label and optional labels for retry.

## Issue Drafts and Destination Clients

A link candidate exports only:

- the approved URL
- non-URL note text from its source message
- the source timestamp
- a hashed source marker

Other URLs in the same message, chat identifiers, phone numbers, Apple Account
addresses, attachments, reactions, and surrounding messages remain local.

When note text is available, it supplies the issue title. Otherwise the title is
generated locally as `Read: domain/path`. Preview content is never used in the
issue draft or retained in local state.

A whole-message candidate exports its prefix-stripped text, source timestamp,
and hashed source marker. Titles are derived locally from the first meaningful
line and bounded to the importer's practical title length.

Before review, the importer reads existing issues from the configured GitHub
repository or Linear team. An exact candidate source marker or exact URL already
represented in an issue is marked **Already captured** and excluded by default.
The summary may explicitly override an exact-URL match; source-marker matches
cannot be recreated.

The GitHub client uses `gh issue create` without `shell=True`; bodies are supplied
through a mode-0600 temporary file rather than command arguments. The Linear
client uses the fixed HTTPS GraphQL endpoint, resolves the six expected label
names to team label IDs, paginates issue reads, and sends the API key only in the
authorization header. It fails closed if an expected label is missing or
ambiguous and never writes the key to config. A candidate becomes **Captured**
only after the destination returns an issue URL.

## Local State

Machine-local configuration and state are not stored in the dotfiles repository:

```text
~/.config/imessage-todo/config.json
~/Library/Application Support/imessage-todo/state.sqlite3
```

Both use mode `0600`. Configuration contains selected internal chat identifiers,
the fixed initial review start date, and either the target repository or Linear
team ID. It does not contain the Linear API key. State contains only source
identifiers, hashes, occurrence identities, decisions, failure details, and
returned issue URLs. It does not contain message bodies or copied URLs beyond
the minimum hash or receipt data needed for identity.

Candidates are re-read from Messages on later reviews. Approved retries have a
hashed local decision, so a missing source is reported as unavailable. Unstaged
Pending candidates are deliberately not inventoried because browsing and
canceling must make no state change; if Messages deletes one before it is
staged, it no longer appears rather than being retained in a private archive.

A dismissal applies to the reviewed occurrences. A newly received occurrence of
the same URL becomes a new Pending candidate.

## Failure Semantics

- Missing Full Disk Access stops before reading candidates or changing state and
  prints precise setup guidance.
- An unavailable or changed Messages schema stops with a diagnostic; it never
  treats zero decoded messages as a successful empty review.
- Messages with encoded content that version 1 cannot decode are counted and
  reported. The implementation must measure this gap before deciding whether a
  decoder dependency is justified.
- Authentication, destination-read failure, or incomplete Linear label
  configuration stops before the picker so duplicate status is never presented
  as complete when it is unknown.
- During creation, successful issues are recorded independently. Failed creates
  remain Approved for retry, successful candidates are never recreated, and the
  final summary lists every returned URL and every retained failure.
- Local state updates for a returned issue URL and its candidate receipt occur in
  one SQLite transaction.

## Repository Changes

Implementation should remain small:

```text
STOWED/agents/.local/bin/imessage-todo
STOWED/agents/.local/share/imessage-todo/ingest.py
_scripts/test-imessage-todo-ingest.py
_docs/imessage-todo-ingestion.md
_docs/imessage-todo-ingestion-plan.md
_docs/todo-workflow.md
_docs/architecture/system-overview.md
```

The tracked wrapper locates the standard-library Python implementation. Update
the existing `.gitignore` allowlist for these two `.local` paths. Reuse the
already managed `fzf`, optional `gh`, Python standard-library HTTP, and SQLite
tooling; do not add an application framework, SDK, or service.

## Validation

Automated tests use a synthetic Messages-shaped SQLite fixture, fake `fzf` and
`gh` executables, and scripted Linear GraphQL responses. They must not read real
messages or contact GitHub or Linear.

Cover at least:

- fixed two-calendar-month initial boundary and incremental discovery
- multiple selected source conversations
- prefix precedence over link splitting
- one candidate per link in unprefixed messages
- exact repeated-URL consolidation and occurrence counts
- control-character and multiline display sanitization
- Create, Dismiss, Pending, cancel, workflow-label correction, and optional
  label combinations
- per-link exclusion of unapproved sibling URLs
- exact existing-issue matches and explicit URL override
- no raw message content in state or logs
- missing Full Disk Access and schema-drift diagnostics
- partial destination success, retry, and no recreation of successes
- Linear team and exact-label preflight, pagination, authorization transport,
  label-ID mapping, generic private-data-safe errors, and key removal from the
  parent and child-process environments
- newly received occurrences after an earlier dismissal

## Rollout

1. Implement and pass fixture tests without accessing the real Messages database
   or either live issue service.
2. Run a read-only access and schema probe from the personal MacBook terminal.
3. Grant Full Disk Access only to the chosen local runner if the probe is denied.
4. Run `setup`, select the exact self-conversations, and inspect a dry review with
   all writes disabled.
5. Confirm unsupported or undecodable message counts are acceptable or add the
   smallest justified decoder before continuing.
6. Capture one link candidate and one text candidate in the configured
   destination, then repeat the review to prove both are Already captured.
7. Review the remaining two-month inventory in small batches.
8. Use the manual workflow for at least one week before reconsidering scheduling.

## Acceptance Criteria

- No message content leaves the Mac before final confirmation.
- Selecting one of several links never exports its unselected siblings.
- Canceling review makes no local or destination changes.
- Every successful capture returns and records a durable issue URL.
- Repeating a completed review creates no duplicate issues.
- Pending and failed candidates remain reviewable; dismissal is always explicit.
- The personal Messages database remains the only local source of message text.
