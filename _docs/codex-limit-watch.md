# Codex weekly-limit watcher

`codex-limit-watch` polls the authenticated local Codex account meter once per
minute and sends macOS and optional ntfy/iPhone notifications when the main
weekly usage percentage drops. A drop covers both a reset to zero and a
provider-side allowance increase that lowers the used percentage. The installed
LaunchAgent is one-shot: after that first reset alert succeeds through every
enabled channel, it unloads itself and stops polling.

This is intentionally separate from `ai-credits`. The latter estimates a work
account's allowance from local token metadata; this watcher reads the exact
account meter returned by the installed Codex app server. It stores only limit
IDs, usage percentages, reset timestamps, check times, and errors under
`~/.local/state/codex-limit-watch/`.

The optional ntfy configuration is a separate machine-local file at
`~/.config/codex-limit-watch/ntfy.json`. It is created with mode `0600` and is
never part of the Stow package.

## Install and start

From the dotfiles checkout:

```bash
cd ~/.dotfiles
python3 -B _scripts/local-config.py --simulate
python3 -B _scripts/local-config.py
stow --no-folding --dir="$PWD/STOWED" --target="$HOME" --verbose codex-limit-watch
plutil -lint "$HOME/Library/LaunchAgents/com.kvams.codex-limit-watch.plist"
codex-limit-watch check
codex-limit-watch test-notification
launchctl bootstrap \
  "gui/$(id -u)" \
  "$HOME/Library/LaunchAgents/com.kvams.codex-limit-watch.plist"
```

Setup renders `_templates/com.kvams.codex-limit-watch.plist` as a regular local
file, with the executable path resolved under the selected home directory. Stow
links the watcher command and source. Existing regular plist files remain
unchanged; a legacy repository link is backed up and detached, preserving job
settings while resolving the executable for this host. Follow the
[setup guide](setup.md) for prerequisites and the Codex config migration.

To regenerate an existing regular plist, first stop the job if it is loaded,
back up the local plist and move it aside, then rerun `local-config.py`. Review
and validate the new plist before explicitly bootstrapping it again. Updating
the template or restowing the package does not reload a running job.

The first check records a baseline and does not notify. The LaunchAgent runs the
same check every 60 seconds with `--stop-after-reset`. Network, authentication,
or notification failures keep the previous baseline and polling active so the
alert can be retried. After the first successfully delivered reset alert, the
watcher records completion and unloads the LaunchAgent.

## Add iPhone notifications with ntfy

Create a random 128-bit topic and print the subscription URL:

```bash
codex-limit-watch configure-ntfy
```

In the ntfy iPhone app, add the printed `https://ntfy.sh/<topic>` URL. No message
is published yet. After reviewing and accepting the privacy boundary below,
explicitly enable publishing and send a real test through both channels:

```bash
codex-limit-watch enable-ntfy
codex-limit-watch test-notification
```

Send the current live percentage to the configured iPhone topic at any time:

```bash
codex-limit-watch send-current
```

The LaunchAgent reads the local configuration on its next run; it does not need
to be restarted. The public ntfy.sh service treats an anonymous topic name as a
shared secret, so do not commit or post the generated URL. The reset message is
temporarily processed by ntfy.sh and the iOS push path uses Firebase and Apple
Push Notification service. Use an authenticated or self-hosted ntfy server if
that boundary is not acceptable.

Inspect the saved status and running job with:

```bash
codex-limit-watch status
launchctl print "gui/$(id -u)/com.kvams.codex-limit-watch"
```

## Module interface

The command is the module's external interface. The LaunchAgent knows only
`codex-limit-watch check`; callers do not need to know about app-server framing,
state locking, reset detection, publisher ordering, or notification formatting.

| Command | Contract |
| --- | --- |
| `check [--stop-after-reset]` | Read the live meter once, compare it with metadata-only state, notify on a main-bucket usage drop, then save the new baseline. The LaunchAgent uses the flag to unload itself after successful delivery. |
| `status [--json]` | Read saved metadata without polling or publishing. The JSON form is the machine-readable inspection seam. |
| `configure-ntfy` | Create a local `0600` configuration with publishing disabled. With no topic argument, generate 128 random bits. |
| `enable-ntfy` | Explicitly cross the reviewed third-party publishing boundary. |
| `test-notification` | Perform real side effects through every enabled notification adapter. |
| `send-current` | Poll the live meter and publish the current main-bucket percentage to enabled ntfy. It does not alter the reset baseline. |
| `rearm` | Clear one-shot completion and save a fresh live baseline. It does not bootstrap the LaunchAgent. |

Every command returns zero on success and nonzero on a visible failure. A new
command that performs an external write must use an explicit verb; inspection
commands must remain side-effect free.

## Runtime flow and data contracts

The implementation is one deep module with a small CLI interface and these
internal seams:

| Phase | Current implementation | Contract |
| --- | --- | --- |
| Read | `read_account_rate_limits()` | Return one decoded `account/rateLimits/read` result or raise `WatchError`; never persist the raw response. |
| Normalize | `weekly_windows()` | Convert supported 10,080-minute buckets into `WeeklyWindow` values and ignore unrelated or malformed windows. |
| Detect | `detect_resets()` | Purely compare previous and current values. Today only a decrease in the main `codex` bucket is a reset transition. |
| Publish | `notify_macos()` and `notify_ntfy()` | Accept one normalized `ResetTransition`; either deliver or raise `WatchError`. Notification adapters never read the Codex source. |
| Orchestrate | `check_once()` | Hold the process lock, run the phases in order, advance state only after all enabled notification adapters succeed, and optionally unload the one-shot LaunchAgent. |

`WeeklyWindow` is the normalized source contract:

```text
limit_id: string
used_percent: integer
resets_at: optional Unix timestamp in seconds
window_duration_mins: integer
```

`ResetTransition` is the notification contract:

```text
limit_id: string
previous_used_percent: integer
current_used_percent: integer
previous_resets_at: optional Unix timestamp in seconds
current_resets_at: optional Unix timestamp in seconds
```

The state file is versioned by `STATE_VERSION`. It stores normalized windows,
check/error times, and the last successful transition only. Any incompatible
state-shape change must increment the version and either supply an explicit
migration or fail visibly; do not reinterpret old state silently.

The separate `NtfyConfig` contains delivery configuration and the topic secret.
It is not part of watcher state, must remain a regular local file with mode
`0600` or stricter, and must never appear in `status --json`, logs, fixtures, or
tracked files.

## Extension framework

Use this as a reference implementation for other small local watchers. Do not
extract a generic framework package until a second real watcher needs the same
code. One source adapter is still a hypothetical source seam; macOS and ntfy
are two real notification adapters and therefore already justify their seam.

### Add a notification adapter

1. Implement a function that accepts a normalized `ResetTransition` and an
   optional test flag. Hide transport framing, authentication, and formatting
   inside that adapter.
2. Load secrets from a machine-local config file. Enforce restrictive file
   permissions and require an explicit enable step before the first remote
   publish.
3. Make success all-or-error: return only after confirmed delivery acceptance,
   otherwise raise `WatchError` without changing the reset baseline.
4. Add the adapter to `notify()` in a deliberate order and document its privacy
   boundary and retry consequences.
5. Test the adapter with a mock of the true external dependency, plus one test
   through the orchestration or CLI interface. Live delivery remains an
   explicit operator smoke test.

A notification adapter should have roughly this shape, without requiring a
registry or base class:

```python
def notify_example(transition: ResetTransition, test: bool = False) -> None:
    message = notification_message(transition, test=test)
    # Deliver only the reviewed payload, or raise WatchError.
```

### Add another meter or source

Keep provider-specific parsing behind a reader/normalizer pair and emit the
existing `WeeklyWindow` contract. Do not pass raw provider responses into state,
transition logic, or notification adapters. If the new source has fundamentally
different time or reset semantics, introduce a new normalized type and detector
instead of weakening `WeeklyWindow` with optional provider-specific fields.

Only introduce a formal source port when there are at least two production
adapters. At that point, inject the reader into orchestration and use an
in-memory adapter in tests; keep transport details out of the external CLI
interface.

### Add another transition policy

Keep detection pure: accept previous and current normalized values and return
transition values without performing I/O. Examples might include threshold
crossings or a reset-timestamp change, but each policy needs a named transition
contract so publishers do not infer meaning from raw numbers.

### Add another command

Add the verb in `parser()` and dispatch it in `main()`. Reuse normalized data and
publisher functions rather than reproducing app-server or HTTP logic. Commands
that read live state must say so; commands that use cached state must not imply
freshness.

### Supported test seams

These environment overrides are implementation seams for isolated tests and
controlled host setups:

| Variable | Purpose |
| --- | --- |
| `CODEX_LIMIT_WATCH_STATE_DIR` | Redirect metadata-only state. |
| `CODEX_LIMIT_WATCH_NTFY_CONFIG` | Redirect private ntfy configuration. |
| `CODEX_LIMIT_WATCH_CODEX` | Select the Codex executable used by the reader. |

They are not required caller configuration and should not grow into a generic
environment-driven plugin mechanism.

## Failure and delivery semantics

- The first successful `check` establishes a baseline and never alerts.
- A concurrent check exits successfully without starting a second poll.
- Missing authentication, schema drift, a missing main weekly bucket, network
  failure, or notification failure returns nonzero, records `lastError`, and
  appends a metadata-only error to `watch.log`.
- State advances only after every enabled notification adapter succeeds. The
  next minute retries the same transition after a failure.
- The installed LaunchAgent passes `--stop-after-reset`. It records
  `watchCompletedAt` and unloads itself only after successful delivery through
  all enabled channels. Once unloaded, no every-minute process remains.
- Delivery is therefore **at least once**, not exactly once. ntfy currently runs
  before macOS; if ntfy succeeds and macOS then fails, ntfy may receive the same
  alert again on retry. New adapters must tolerate duplicates or add a reviewed
  idempotency mechanism.
- A scheduled `resetsAt` change alone does not trigger an alert. A decrease in
  the main `codex` `usedPercent` does. The separate Spark bucket is retained for
  diagnosis but never triggers the main reset alert.

## Privacy invariants

Any extension must preserve all of these:

- Never store or publish prompts, responses, repository paths, filenames, tool
  output, authentication material, or raw account-meter responses.
- Keep state and logs metadata-only and mode `0600` inside a mode `0700`
  directory.
- Keep topic names, tokens, and other delivery secrets outside Git and out of
  ordinary status output.
- Require explicit operator approval before enabling a new remote destination.
- Send only the minimum event payload necessary for the alert.
- Prefer HTTPS and fail closed on invalid configuration or uncertain schemas.

## Extension validation checklist

Run the static suite after every extension:

```bash
PYTHONDONTWRITEBYTECODE=1 \
  python3 -m unittest _scripts/test-codex-limit-watch.py
bash -n STOWED/codex-limit-watch/.local/bin/codex-limit-watch
shellcheck STOWED/codex-limit-watch/.local/bin/codex-limit-watch
plutil -lint \
  "$HOME/Library/LaunchAgents/com.kvams.codex-limit-watch.plist"
git diff --check
```

If an extension changes a package, provisioning, managed-target, or validation
relationship, update `_docs/architecture/system-overview.md` and run:

```bash
bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md
```

Static tests do not validate live authentication, Notification Center, ntfy,
APNs, or a real reset. Run only the smallest explicitly approved live smoke test
for the adapter being changed, then confirm the LaunchAgent run count and last
exit code.

### Deliberate non-goals

Until a second consumer proves the need, do not add dynamic plugin discovery,
an event bus, background worker pool, dependency-injection framework, arbitrary
code loading, or a generic scheduler. The LaunchAgent supplies scheduling; the
CLI remains the narrow interface; the Python file keeps related knowledge local.

## After completion or rearming later

After the reset alert, `status` retains the completion time while the
LaunchAgent is unloaded. Manual commands such as `status` and `send-current`
still work because they run directly rather than through the scheduler.

To watch one future reset, explicitly rearm, then load the LaunchAgent again:

```bash
codex-limit-watch rearm
launchctl bootstrap \
  "gui/$(id -u)" \
  "$HOME/Library/LaunchAgents/com.kvams.codex-limit-watch.plist"
```

## Stop and rollback

Stop the watcher without removing its tracked files:

```bash
launchctl bootout \
  "gui/$(id -u)" \
  "$HOME/Library/LaunchAgents/com.kvams.codex-limit-watch.plist"
```

Remove its home-directory links afterward if desired:

```bash
cd ~/.dotfiles/STOWED
stow -D --target="$HOME" codex-limit-watch
```

Unstowing removes the LaunchAgent link and preserves its repository source.

Neither command deletes the metadata-only state directory. Move that directory
aside if a fresh baseline is needed.

Disable iPhone publishing recoverably by moving the private configuration aside:

```bash
mv ~/.config/codex-limit-watch/ntfy.json \
  ~/.config/codex-limit-watch/ntfy.json.disabled
```
