# iMessage Todo Ingestion

Status: Implemented on 2026-08-11 with synthetic fixture coverage. Personal-Mac
Messages access and live GitHub creation still require the operator smoke test
in [`imessage-todo-ingestion.md`](imessage-todo-ingestion.md).

## Goal

Review selected messages sent to or from the owner on the personal MacBook and
create durable issues in the private `sethkvam/todo` repository. Message content
must remain local until the owner explicitly approves a candidate.

The first review covers a fixed two-calendar-month history window. Later reviews
add newly arrived messages incrementally while preserving unresolved candidates.

## Boundaries

Version 1 is:

- manual and on demand
- limited to explicitly selected self-conversations
- reviewed through a local `fzf` picker
- one-way from Messages to GitHub Issues
- authenticated through the existing GitHub CLI session

Version 1 does not add a background job, local web server, native Mac app,
write-enforcing Codex hook, webpage metadata fetcher, attachment importer, or
second copy of message content.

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

`setup` uses `fzf` multi-select to choose exact source conversations. `review`
shows candidates newest first with a sanitized local preview. Raw message text
is never interpolated into shell commands; subprocesses receive opaque candidate
identifiers and data through standard input or mode-0600 temporary files.

Review is a loop with three outcomes:

- `Tab` selects one or more candidates.
- `Enter` stages the selection for **Create**.
- `Ctrl-X` stages the selection for **Dismiss**.
- `Esc` leaves all remaining candidates **Pending** and opens the final summary.

Nothing is written to local state or GitHub while browsing. The summary lists
the staged creates and dismissals, permits changing the workflow label to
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

## GitHub Issue Drafts

A link candidate exports only:

- the approved URL
- non-URL note text from its source message
- the source timestamp
- a hashed source marker

Other URLs in the same message, chat identifiers, phone numbers, Apple Account
addresses, attachments, reactions, and surrounding messages remain local.

When note text is available, it supplies the issue title. Otherwise the title is
generated locally as `Read: domain/path`. The importer does not request the URL
or fetch webpage metadata.

A whole-message candidate exports its prefix-stripped text, source timestamp,
and hashed source marker. Titles are derived locally from the first meaningful
line and bounded to GitHub's practical title length.

Before review, the importer reads existing issues from `sethkvam/todo`. An exact
candidate source marker or exact URL already represented in an issue is marked
**Already captured** and excluded by default. The summary may explicitly
override an exact-URL match; source-marker matches cannot be recreated.

Use `gh issue create` without `shell=True`. Bodies are supplied through a
mode-0600 temporary file rather than command arguments. A candidate becomes
**Captured** only after GitHub returns an issue URL.

## Local State

Machine-local configuration and state are not stored in the dotfiles repository:

```text
~/.config/imessage-todo/config.json
~/Library/Application Support/imessage-todo/state.sqlite3
```

Both use mode `0600`. Configuration contains selected internal chat identifiers,
the fixed initial review start date, and the target repository. State contains
only source identifiers, hashes, occurrence identities, decisions, failure
details, and returned issue URLs. It does not contain message bodies or copied
URLs beyond the minimum hash or receipt data needed for identity.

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
- GitHub authentication or repository-read failure stops before the picker so
  duplicate status is never presented as complete when it is unknown.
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
```

The tracked wrapper locates the standard-library Python implementation. Update
the existing `.gitignore` allowlist for these two `.local` paths. Reuse the
already managed `fzf`, `gh`, and SQLite tooling; do not add an application
framework or service.

## Validation

Automated tests use a synthetic Messages-shaped SQLite fixture and fake `fzf`
and `gh` executables. They must not read real messages or contact GitHub.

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
- partial GitHub success, retry, and no recreation of successes
- newly received occurrences after an earlier dismissal

## Rollout

1. Implement and pass fixture tests without accessing the real Messages database.
2. Run a read-only access and schema probe from the personal MacBook terminal.
3. Grant Full Disk Access only to the chosen local runner if the probe is denied.
4. Run `setup`, select the exact self-conversations, and inspect a dry review with
   all writes disabled.
5. Confirm unsupported or undecodable message counts are acceptable or add the
   smallest justified decoder before continuing.
6. Capture one link candidate and one text candidate, then repeat the review to
   prove both are Already captured.
7. Review the remaining two-month inventory in small batches.
8. Use the manual workflow for at least one week before reconsidering scheduling.

## Acceptance Criteria

- No message content leaves the Mac before final confirmation.
- Selecting one of several links never exports its unselected siblings.
- Canceling review makes no local or GitHub changes.
- Every successful capture returns and records a durable issue URL.
- Repeating a completed review creates no duplicate issues.
- Pending and failed candidates remain reviewable; dismissal is always explicit.
- The personal Messages database remains the only local source of message text.
