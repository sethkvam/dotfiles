# iMessage Todo Ingestion

This is an optional personal-inbox workflow for explicit use of the importer.
It does not configure repository work tracking or agent capture instructions.

Local SQLite mode is implemented: `imessage-todo review --local` saves explicitly
approved content and all confirmed occurrence decisions in one local transaction.
The UUID is the capture receipt. This mode uses local receipt reconciliation and
works without a remote issue scan. The same selected self-conversation picker,
Create/Dismiss/Pending choices, exact-URL override, and final confirmation remain.
Canceled/dry reviews create no inbox records. Pending/dismissed content remains in
Messages; approved title/notes/URLs are retained in private `inbox.sqlite3`.
GitHub promotion requires separate exact-draft approval in the app.

See [setup, migration, recovery, and cutover](imessage-todo-inbox-operations.md).
The sections below document the retained **legacy GitHub/Linear mode**, its
metadata-only `state.sqlite3`, and its separate external capture receipt semantics.
Run that legacy mode only as an intentionally separate workflow after local cutover.

`imessage-todo` is a manual, local review tool for turning explicitly chosen
Messages conversations into issues in either private
[`sethkvam/todo`](https://github.com/sethkvam/todo) or one configured Linear
team. It is not a background importer: a message stays on the Mac until it is
selected, reviewed in the final summary, and confirmed.

Use it only on the personal Mac that has access to the selected Messages
conversations. GitHub remains the legacy importer's default destination.
Linear is an optional personal-inbox destination; promotion
from Linear into a repository issue remains a separate manual decision. Do not
configure GitHub-Linear synchronization for this importer.

## Before You Start

The managed `agents` Stow package supplies the command. From the dotfiles
checkout, refresh that package without changing any unrelated package:

```bash
mkdir -p "$HOME/.local/bin" "$HOME/.local/share/imessage-todo"
cd /path/to/.dotfiles/STOWED
stow --target="$HOME" --verbose agents
hash -r
command -v imessage-todo
```

The runner always needs Python 3.11 or newer and `fzf`. Choose exactly one
destination during setup.

For the default GitHub destination, authenticate `gh` so it can read and create
issues in `sethkvam/todo`. Confirm access without displaying credentials:

```bash
gh auth status
gh repo view sethkvam/todo
```

For Linear:

1. Create or choose the personal-inbox team.
2. In that team, create these six exact, non-group labels: `inbox`, `explore`,
   `implement`, `work-related`, `shopping-action`, and `non-tech`.
3. From the team page, use `Cmd-K` and **Copy model UUID**. Setup requires this
   team UUID, not only the team key.
4. In Linear **Security & access**, create a personal API key restricted to the
   selected team with only **Read** and **Create issues** permissions. The key is
   never written to the dotfiles repository or the local importer config.

Inject the key only for the command that needs it. If it is stored in macOS
Keychain as account `$USER` and service `imessage-todo-linear`, this keeps the
secret itself out of shell history:

```bash
LINEAR_API_KEY="$(security find-generic-password \
  -a "$USER" -s imessage-todo-linear -w)" imessage-todo doctor
```

When Linear is selected, the importer removes `LINEAR_API_KEY` from its process
environment immediately after constructing the client. It also strips that
variable from every spawned `fzf` or `gh` process environment.

macOS Full Disk Access (FDA) is also required. In **System Settings → Privacy
& Security → Full Disk Access**, enable only the terminal application that
will run `imessage-todo`, then quit and reopen that terminal. Do not grant FDA
to Codex or a broad agent runtime, copy `chat.db`, or expose its contents to
an agent. The tool reads Messages locally; it does not need a database copy.

Run the preflight from that same terminal:

```bash
imessage-todo doctor
```

`doctor` checks Python, `fzf`, Messages-database access and schema, local
config/state readability, and the configured destination. GitHub checks require
`gh`; Linear checks require the runtime token, team access, and all six labels.
A failed required check returns nonzero: stop there and correct the reported
condition. It does not make an issue or alter Messages.

## First Setup and Safe Smoke Test

1. Run `imessage-todo setup` for the default GitHub destination, or
   `imessage-todo setup --linear-team <TEAM_UUID>` for Linear. Use the local
   `fzf` multi-select to choose the exact self-conversation(s) in scope. Use
   `Tab` to select and `Enter` to accept. Do not select a broad or uncertain
   conversation. Rerunning setup replaces the selected destination.
2. Setup records a fixed start date two calendar months before the setup date,
   in the Mac's local timezone. This is the initial review window; later runs
   discover new messages incrementally rather than moving that boundary.
3. Start the no-write review:

   ```bash
   imessage-todo review --dry-run
   ```

   For Linear, inject `LINEAR_API_KEY` into this command as shown above. The dry
   run performs local discovery, remote read/reconciliation, picker staging,
   and summary rendering, but it never persists a dismissal or approval and
   never creates an issue. Check the reported unsupported/encoded-content count
   before proceeding. A nonzero count is a visible coverage limit, not a
   successful decode; do not add a decoder unless the gap is measured and
   warrants it.
4. For a live smoke test, run `imessage-todo review`. Select one low-sensitivity
   link candidate and one low-sensitivity text candidate. Confirm both issue
   drafts, create them, and note the returned issue URLs.
5. Run `imessage-todo review` again. Both smoke candidates should be marked
   **Already captured** and must not be recreated. Only after this repeat check
   should you process the rest of the two-month inventory, in small batches.

Fixture tests validate the command logic against a synthetic Messages-shaped
database and fake `fzf`, `gh`, and Linear GraphQL responses. They do not prove
personal-Mac FDA, Messages schema compatibility, selected-conversation
correctness, or live destination behavior. The doctor, dry review, two-item
create, and repeat check above are the manual production checks for each
configured destination.

## Measure review startup

Run this in your usual terminal with Messages access:

```bash
imessage-todo review --dry-run --timings
```

The optional timing lines on stderr report remote reconciliation, local message
discovery, and candidate preparation in seconds. They contain fixed stage names
and durations only. They exclude picker time, confirmation time, and issue
creation. A failed stage still reports its elapsed time. Ordinary review output
stays unchanged when the flag is absent.

GitHub reconciliation now requests all pages of open and closed issues through
`gh api graphql --paginate --slurp`, selecting only issue URLs and bodies. It
rejects partial or malformed responses before the picker opens. The previous
1,000-issue limit could miss an older capture; increasing an arbitrary limit
would leave the same failure at a later date. Review no longer makes a redundant
repository preflight request; `doctor` retains its explicit access check.

Use the stage timings from a few normal reviews to choose the next improvement.
Keep remote duplicate checks fresh. Do not add a cache or move writes ahead of
confirmation to reduce startup time. Synthetic timing results and the first
cleanup decision are in [the CLI review](research/cli-cleanup-2026-09-06.md).

## Select a date range in one step

To stage all uncaptured items from August 16 through September 6 for Create:

```bash
imessage-todo review --since 2026-08-16 --until 2026-09-06 --create-all
```

`--since` and `--until` are inclusive local calendar dates; either may be
omitted. They narrow the configured discovery window, without changing setup
or selecting additional conversations. Messages are filtered before repeated
URLs are grouped, so notes from outside the range stay outside the batch.
Omit `--create-all` to review the date range with ordinary manual selection.

`--create-all` opens the picker with matching fresh items staged for Create.
Exact URL duplicates remain Pending; source-marker matches cannot be recreated.
Use `Ctrl-P` to return selected items to Pending or `Ctrl-X` to dismiss them.
Press `Esc` to review the summary, keep or adjust each item's labels, and type
`CONFIRM` to apply the batch. Add `--dry-run` to try this without writes.
Previously approved retries within the range retain the existing retry behavior;
retries outside the range remain untouched.

## Review Controls and Confirmation

Candidates are shown newest first. An explicit `todo:`, `explore:`, or
`implement:` prefix (including `add ...:`) is one whole-message candidate. An
unprefixed message with links is split into one candidate per HTTP(S) link;
unprefixed text without a link is one inbox candidate. The preview is local
and sanitized.

In the review picker:

- `Tab` selects one or more candidates.
- `Enter` stages the selected candidates for **Create**.
- `Ctrl-X` stages the selected candidates for **Dismiss**.
- `Ctrl-P` returns selected candidates to **Pending**, so a staged decision can
  be revised without canceling the batch.
- `Esc` opens the final summary.

Running `imessage-todo` with no arguments starts this same review flow. After an
action, the next picker view restores the most recently selected row instead of
jumping to the top.

The picker keeps every candidate visible and shows its current state. Its
filter matches the local, sanitized row text; message content is sent to `fzf`
over standard input rather than command-line arguments. Pending is cyan, Create
is green, and Dismiss is red while their uppercase text labels remain the
primary distinction. Setting `NO_COLOR` disables both embedded ANSI styling and
the picker palette while preserving those text labels.

When the inventory contains links, the lower preview pane recognizes public
`x.com` and `twitter.com` Post URLs and requests their visible Post text and
attribution from X's unauthenticated `https://publish.x.com/oembed` endpoint.
Only the canonical public Post URL is sent; the local note, Messages identifiers,
destination credentials, cookies, and environment proxies are not. Redirects
and non-X hosts are never followed. Preview timeouts, private/deleted Posts, and
unsupported responses show a non-fatal fallback while the URL and local note
remain reviewable.

The summary reports Create, Dismiss, and Pending counts, then shows every
staged Create and Dismiss. Each Create keeps one
workflow label (`inbox`, `explore`, or `implement`) and may also carry
`work-related`, `shopping-action`, and/or `non-tech`. Enter comma-separated
labels such as `inbox,shopping-action`; entering only optional labels keeps the
current workflow label. Enter `none` to clear optional labels, or press Enter
to keep the full current selection. Choose the explicit final confirmation to
apply the batch. In `--dry-run` mode, the confirmation states that no state or
GitHub change will be made. Canceling that summary makes no state or GitHub
change; anything still undecided remains Pending.

A previously Approved failure is already durable retry state, so it bypasses
the reversible fresh-candidate picker and remains staged for Create in the
summary. Cancel the summary to defer that retry without changing its state.

An existing issue carrying the same exact source marker, or (for links) the
same exact URL, is shown as **Already captured**. Source-marker matches cannot
be created again. An exact URL match may be explicitly overridden at the
summary when it is genuinely a separate item. Repeated exact URLs in the
current inventory are one candidate with an occurrence count; URL rewriting,
redirect fetching, and tracking-parameter cleanup are not part of v1.

## Privacy and Local Files

The tool stores machine-local control data, never in this repository:

```text
~/.config/imessage-todo/config.json
~/Library/Application Support/imessage-todo/state.sqlite3
```

Both files are mode `0600`. Configuration contains chosen internal conversation
identifiers, the fixed initial start date, and the selected GitHub repository or
Linear team ID. It never contains the Linear API key. State
holds identifiers/hashes, decisions, failures, and returned issue URLs—not
message bodies. Avoid opening, copying, syncing, or pasting either file into a
ticket or chat.

For a selected link, the issue receives only that URL, its non-URL note,
timestamp, and a hashed source marker. Other links in that message and
conversation identifiers remain local. A whole-message capture exports only
its prefix-stripped text, timestamp, and marker. Titles are generated locally;
X preview text is never added to the issue or durable local state. The public
Post URL exists only in a mode-0600 manifest inside a temporary mode-0700
directory while that picker view is open, then is removed.

Source text is always reread from Messages. If an Approved retry later cannot
be read or was deleted, the tool reports it as unavailable rather than
retaining a second archive of message content. Unstaged Pending items are not
inventoried in local state; if Messages deletes one before it is staged, it no
longer appears in review.

## Recovery

| Symptom | Safe response |
| --- | --- |
| FDA is missing | Stop. Enable FDA only for the terminal running the tool, reopen it, then run `imessage-todo doctor` again. Do not grant Codex broad access or copy the Messages database. |
| Doctor reports schema drift or unsupported content | Stop before live review. Keep the diagnostic/count, update the tool or measure the decoding gap, and rerun the dry review. Never treat an empty decoded inventory as success after a schema failure. |
| `gh` authentication or repository access fails | Run `gh auth status` and `gh repo view sethkvam/todo`, repair the CLI session outside this tool, then rerun `doctor`. The picker does not proceed when duplicate status is unknown. |
| Linear authentication, team access, or label validation fails | Verify `LINEAR_API_KEY` is present only for this command, the configured team UUID is correct, and all six exact labels exist once in that team. Rerun `doctor`; the picker does not proceed when duplicate status is unknown. |
| Some issue creates fail | Successful returned URLs are retained individually. Failures remain Approved for retry; fix the reported destination problem and rerun `imessage-todo review`. Do not manually mark a failed item captured. |
| Local state is lost | Stop and use a live review after restoring or recreating configuration. Destination reconciliation marks exact source/URL matches as Already captured before writes, but review the final summary carefully because local receipt history was lost. |
| An Approved retry source message is unavailable | Treat it as unavailable, not captured. Recover the message only from Messages if it is still available; otherwise leave it out or create a new item manually from information you are permitted to retain. |

A dismissal applies only to the reviewed occurrence. A later occurrence of the
same URL is a new Pending candidate and can be reviewed normally.

## Remove or Pause the Tool

To pause, simply stop running it; v1 has no daemon, scheduler, or background
writer. Existing GitHub and Linear issues are unaffected.

The `agents` package also manages other agent files, so do **not** run
`stow --delete agents` just to remove this tool. Instead inspect only the
expected tool links:

```bash
ls -ld "$HOME/.local/bin/imessage-todo" \
  "$HOME/.local/share/imessage-todo/ingest.py"
test -L "$HOME/.local/bin/imessage-todo"
test -L "$HOME/.local/share/imessage-todo/ingest.py"
```

If both `test` commands succeed and these are the expected managed symlinks,
move only those two paths to Trash in Finder. If either check fails, stop and
inspect the path instead of removing it. Do not move the
`~/.local/share/imessage-todo` directory: the setup precreates it as a real
directory. This preserves all other files from the `agents` package. It does
not delete destination issues, Messages, or the local configuration/state;
restowing `agents` restores the command if needed.

If you also want to discard this tool's local setup and receipts, first back up
`~/.config/imessage-todo/config.json` and
`~/Library/Application Support/imessage-todo/state.sqlite3` to an encrypted
location you control, then remove only those exact files through Finder or
another recoverable trash action. Deleting state makes future duplicate
reconciliation rely more heavily on the configured destination, so run the dry
review and inspect the final summary before another live batch.

## Limits of This Release

- No live personal-Mac, GitHub, or Linear validation is included with the
  fixture test result; perform the manual smoke sequence above before regular
  use.
- Messages content is not archived by the tool. It cannot recover a deleted or
  unreadable item, and it cannot report an unstaged Pending item after Messages
  deletes it.
- Attachments, reactions, unreadable edits, and unsupported encoded payloads
  are reported rather than imported. V1 reports counts only; a richer payload
  decoder is a later decision if measured evidence justifies it.
- There is no background job, generic browser metadata fetch, attachment import,
  native app, or Codex hook that writes issues. Link previews are deliberately
  limited to recognized public X Post URLs and are not retained.
