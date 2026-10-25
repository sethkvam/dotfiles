# Codex and Claude limit notifications

`codex-limit-watch` continuously checks the signed-in Codex and Claude account
meters every 60 seconds. It sends macOS and existing ntfy/iPhone notifications
when an allowance returns to **100% remaining**, including unscheduled resets.
It watches Codex's main weekly allowance (and five-hour allowance when present),
plus Claude's weekly and five-hour allowances. Spark and model-specific Claude
allowances are separate and are not monitored.
It also checks ResetBeacon's public forecast every 15 minutes for advance
awareness of extra Codex resets, with clearly labeled third-party advisories.
A private [notification portal](#notification-portal) shows what was sent and
what is scheduled, and edits the [rules](#notification-rules) that decide which
alerts are sent, how loudly, and when.

The service starts automatically at **user login after a reboot**, continues
without an open terminal or coding session, and resumes after sleep. It uses
user credentials and the login Keychain, so it does not run before login or
while the Mac is asleep, powered off, or disconnected. Run this on an awake Mac
for continuous detection. No energy settings are changed by the installer.

## Install or update

From the desired dotfiles checkout, with Codex and Claude Code already signed in:

```bash
python3 _scripts/install-codex-limit-watch.py
codex-limit-watch status
launchctl print "gui/$(id -u)/com.kvams.codex-limit-watch"
launchctl print "gui/$(id -u)/com.kvams.codex-limit-watch.web"
```

The installer copies the command, the watcher and portal modules, the portal's
web assets, and both LaunchAgents to `~/.local/bin`,
`~/.local/lib/codex-limit-watch`, and `~/Library/LaunchAgents`.
It replaces the old three Stow links themselves, preserving the source checkout.
Runtime files are independent of the worktree and remain available if it is
removed. The regular Stow package list leaves these installed files alone;
`STOWED/codex-limit-watch` remains the source for the dedicated installer.
Re-run the installer after changing these sources. Setup does not activate this
account-dependent service automatically on other machines.

Previous installed files are backed up under
`~/.local/state/codex-limit-watch/install-backups/`. The installer explicitly
enables and reloads launchd. `RunAtLoad` starts the first check and
`StartInterval=60` schedules subsequent checks; each invocation exits when its
work is complete. There is no one-shot completion or rearming step.

`python3 _scripts/install-codex-limit-watch.py --target /tmp/example-home --no-start`
installs an isolated copy for inspection without changing launchd.

Stop the service persistently with (repeat with `com.kvams.codex-limit-watch.web`
to stop the portal):

```bash
launchctl disable "gui/$(id -u)/com.kvams.codex-limit-watch"
launchctl bootout "gui/$(id -u)/com.kvams.codex-limit-watch"
```

Re-running the installer enables it again. To restore old code, stop the service,
copy the three previous files from the selected installation backup to their
corresponding home paths, and review state compatibility before restarting.
Older versions cannot read version 4 state; preserve the new state separately before
using a fresh baseline with an older watcher.

## What generates notifications

| Signal | Notification behavior |
| --- | --- |
| Previously used allowance now reports zero usage | Reports 100% remaining, even if the reset timestamp did not change. |
| Live meter advances to a new window after the old deadline | Reports the rollover and the actual current remaining percentage. This catches usage that resumes between polls. |
| Partial usage decrease without a confirmed rollover | Keeps monitoring; an allowance adjustment is not presented as a full reset. |
| Codex next-reset time first becomes known or changes to a previously unreported minute | Sends that account-specific time once per allowance window and displayed minute. A reset alert already includes its next known reset time. |
| Codex banked reset count first appears above zero or increases | Announces available resets; it never redeems them. |
| An unused banked reset approaches its reported expiration | Reminds at 5 days, 3 days, 2 days, 1 day, 8 hours, 1 hour, and 20 minutes, where the provider exposes grant details. |
| New reset-related entry in OpenAI's official changelog RSS | Sends the entry title and official source link, marked as an announcement. |
| Current ResetBeacon forecast reaches at least 80% within 48 hours | Sends a third-party extra-reset advisory, including on first discovery, at most once per 48 hours. |
| A source fails for at least 15 minutes | Sends one attention alert per failure episode; other sources continue. |

The first meter sample establishes a baseline. Upgrading a completed version 1
one-shot watch also establishes a fresh baseline instead of reporting old resets.
An active version 1 baseline is migrated explicitly. State version 3 drops the
one-shot completion marker. Version 4 migrates versions 2 and 3 without losing
queued alerts or allowance baselines and adds expiring forecast advisories, so
successful alerts never stop the service.

Reset timing history is saved separately from the latest meter sample. Changes
to seconds within the displayed minute, a temporarily missing timestamp, usage
changes, or revisiting an already reported future time do not repeat the notice.
Restarts preserve that history and failed deliveries retry the existing event.
On upgrade, existing allowance baselines seed the history, so installing the fix
does not announce their current timing again. History is pruned after those
minutes pass. This optional state field preserves the existing state version.

Polling cannot guarantee observation of every transient state. In particular,
a surprise reset followed by new usage entirely between samples, with no new
window timestamp, cannot be proven. Missed scheduled rollovers can be detected
on the next successful live read. A deadline passing by itself does not prove
that the provider actually reset the allowance.

## Notification rules

`~/.config/codex-limit-watch/rules.json` (schema `version: 1`) decides which
alerts are sent, at which ntfy priority, through which channel, and when. Edit it
from the portal; it is a private local file (mode 0600, no symlink), like
`ntfy.json`. **Without the file the watcher behaves exactly as before**: every
rule on, priority High, iPhone and Mac, every window and reminder, an 80%/48 h
forecast threshold, and a 15-minute health delay. An invalid file never silences
alerts: the watcher falls back to those defaults and reports `rules.json invalid`
in `status` and `watch.log`.

| Rule | Alert | Its own settings |
| --- | --- | --- |
| `reset` | Allowance back to 100% | which of the four windows |
| `timing` | Next reset time changed | minimum move: any, 1 h, 6 h or 1 day |
| `bank_available` | Banked reset available | none |
| `bank_expiry` | Banked reset expiring | which of the seven reminder offsets |
| `news` | Official reset news | none |
| `forecast` | Extra-reset advisory | 48 h threshold 50-95%, one per 24, 48 or 72 h |
| `health` | Monitoring needs attention | failure delay 5, 15, 30 or 60 minutes |

Every rule also has `on`, `priority` (ntfy 1 Min to 5 Urgent) and `channels`
(`ntfy`, `mac`). Global `channels` pause a destination for every rule; they never
change `ntfy.json`, whose `enabled` flag remains the explicit privacy approval.
`quietHours` (`from`, `to`, `urgentBreaksThrough`) holds non-urgent alerts in the
queue until the local end time, DST-aware, so per-channel receipts and retries
stay intact. Each save increments `revision`; a save based on an older revision
is refused rather than overwriting a newer edit.

Every queued alert carries its rule and its window, reminder offset, time shift
or forecast percentage. One pure function, `would_send(event, rules)`, decides
delivery, and the portal's previews replay the same function, so a preview
cannot disagree with what the watcher does. A muted alert is not sent; it is
logged as muted. Manual tests and `send-current` bypass the rules.

## Banked-reset expiration reminders

Each unused reset with a provider-supplied expiration gets reminders at:
**5 days, 3 days, 2 days, 1 day, 8 hours, 1 hour, and 20 minutes** before expiry.
These are elapsed durations (multiples of 24 hours), independent of daylight
saving changes. Delivery is on the first successful poll at or after a threshold.
The message includes the exact local expiration time, current time remaining,
and the number of unused resets in that grant.

Each grant/expiration/threshold is recorded durably, so restarts do not repeat
reminders. If first discovered late, or several thresholds pass while the Mac
is offline, the watcher sends **one catch-up reminder for the most urgent crossed
threshold** and continues with later thresholds. A new urgent reminder replaces
an older undelivered one for that grant. A changed expiration starts a new
schedule; grants from different providers stay separate.

Every send or retry requires a successful fresh read confirming that the grant
still exists and remains unused. Used, withdrawn, paused, and expired grants
lose their queued reminders when confirmed by a complete inventory. Partial
inventories and source errors suspend unconfirmed reminders; they do not invent
consumption or expiration. A delayed send uses the latest remaining quantity,
so partially used multi-reset Claude grants are handled correctly. Reminders
are dropped once the grant expires, even during a source outage. The watcher
never consumes a banked reset.

Codex supplies `rateLimitResetCredits.credits` with IDs, status, and `expiresAt`.
The service may expose only a count or cap detail rows; reminders cover only
returned grants with known expirations. Counts alone are never used to guess
dates. Claude's optional `cedar_ember.grants` can supply `resets_left`, `ends_at`,
`starts_at`, and `paused`. That optional response is not a public API and may
withhold grants from this client. An unavailable or surface-ineligible response
is shown as **unknown**, not as zero banked resets. The regular Claude weekly and
five-hour allowance meters are separate from this grant inventory.

`status` reports bank counts and expiration coverage; `status --json` includes
`resetBanks`. Only one-way fingerprints of provider grant IDs are retained. The
same private ntfy destination and macOS channel deliver these reminders.

## Sources and reliability

Codex uses the installed CLI's documented
[`account/rateLimits/read`](https://learn.chatgpt.com/docs/app-server#6-rate-limits-chatgpt)
request. Both `primary` and `secondary` windows are selected by duration
(10,080 or 300 minutes), always from the main `codex` bucket. This is the provider
meter, separate from the local token-based `ai-credits` estimate.

Claude uses `GET https://api.anthropic.com/api/oauth/usage?cedar_ember=1&skip_spend=1`,
reading `five_hour`, `seven_day`, and optional reset grants. It uses Claude Code's existing default-profile
`Claude Code-credentials` Keychain item in memory. The endpoint is used by the
installed Claude Code 2.1.286 but is **not a documented public API**. The official
[status-line documentation](https://code.claude.com/docs/en/statusline) confirms
those two allowance windows, but the status-line stream alone cannot monitor an
idle account when Claude Code is closed. As the access token expires, the watcher starts a bounded native Claude Code
initialization in safe mode with no user message, no model request, and no
persisted session, then rereads the Keychain. Claude Code owns any renewal and
credential writes. This native initialization succeeded on 2.1.286; renewal of an
actually expired token still needs live expiry-cycle proof. Revoked credentials
or a failed renewal produce a visible attention alert. Open Claude Code to renew
the sign-in if requested. No refresh tokens are copied, rotated by the watcher,
or written into another credential store.

Announcement monitoring reads the
[official RSS feed](https://learn.chatgpt.com/docs/changelog/rss.xml) hourly.
It matches reset language together with usage/quota/allowance language in the
same paragraph, avoiding ordinary Git/UI reset notes. Existing entries are
baselined on first success; new or edited matching entries notify once. Only
OpenAI documentation links are accepted. Feed content is treated as data.

ResetBeacon's documented public
[`GET /api/forecast`](https://resetbeacon.com/api/docs/) estimates the chance of
an extra broad Codex reset within 24 or 48 hours. It does not predict an
individual account's weekly or five-hour deadline. The watcher polls every
15 minutes, displays current probabilities in `status`, and uses the canonical
`answer.headline` and `answer.secondLine` unchanged in advisories. An 80% or
higher 48-hour forecast can notify immediately on first discovery, with one
advisory queued per 48 hours. Changes below that threshold remain visible in
status. This is the watcher's threshold; ResetBeacon's own email rules differ.

Forecasts must have an available `publicationState`, probability display mode,
valid timestamps, and valid probabilities. Stale, expired, and unavailable
forecasts suppress probabilities in status and cancel queued advisories.
A forecast source error suspends retries; queued advisories expire
at `validUntil`. A subsequent successful high forecast refreshes an undelivered
advisory's wording and validity, preserving successful channel receipts. A
lower forecast cancels the advisory. HTTP backoff and health reporting are
independent of the account meters and official RSS.

ResetBeacon is independent of OpenAI, and its model's `accuracyGate` can fail.
The watcher retains usable probabilities as the API requires and includes an
accuracy caveat whenever that gate has not passed. These notifications are
**third-party advisories, not confirmed account resets**. The account meter
remains the authoritative observation for your account. The watcher sends no
credentials or account data to ResetBeacon, makes no community or subscription
POST requests, and performs no X scraping. OpenAI can apply a surprise reset
without an advance signal; this is not a guaranteed reset calendar.

## Delivery and privacy

The existing private ntfy configuration is preserved at
`~/.config/codex-limit-watch/ntfy.json`; it must be a local file with mode `0600`.
A new setup can use:

```bash
codex-limit-watch configure-ntfy
# Subscribe to the privately printed topic URL in the iPhone ntfy app.
codex-limit-watch enable-ntfy
codex-limit-watch test-notification
```

An anonymous ntfy topic is a shared secret. Notifications send provider/window
names, allowance percentages, reset times, public announcement links,
third-party forecast wording and probabilities, and
sanitized monitoring errors through the configured ntfy server. The iOS push
path also involves Firebase and APNs. New configurations start disabled; enabling
publishing is an explicit action. Keep topics and credentials out of Git and
shared output. The user's existing enabled destination also receives Claude
alerts after installing this update.

State, the durable alert queue and the sent-alert log contain normalized meter
metadata and exact notification payloads only. They live in `~/.local/state/codex-limit-watch/`
(directory `0700`, state/logs `0600`). `delivered.jsonl` records each finished
alert: rule, title, message, priority, its tags, and the time each channel
succeeded, or `muted`. Raw API responses, account emails, prompts, responses,
project paths, and credentials are not stored or published. Logs rotate at
approximately 1 MB with one previous file. The log starts with this version;
earlier alerts were never recorded.

Each check saves observed windows and queued events **before** publishing. It
records success separately for ntfy and macOS. A failed channel retries without
resending through a channel whose success was saved; a failure cannot block
reading the other provider. A process crash after server acceptance but before
saving the receipt may duplicate an alert (at-least-once delivery). Queued alerts
survive restarts and usage rising again. HTTP 429/503 responses with `Retry-After` defer that provider's next request;
missing retry guidance defaults to five minutes. Other sources keep polling.
The iPhone itself still needs an active
subscription, notification permissions, and connectivity; server acceptance is
not proof that a person saw an alert.

## Commands and verification

The command is the public interface. Internally, provider readers return raw
responses only to their normalizers; `LimitWindow` carries a stable window ID,
used percentage, reset timestamp, and duration. `detect_resets` is a pure
comparison that emits `ResetTransition` values. Notification adapters receive
only a normalized title and message. Add a new source at these seams and give
it independent health state, rather than coupling it to another source's poll.
An incompatible state change requires a version bump and explicit migration.
Keep inspection commands read-only and notification commands explicit; do not
pass raw provider responses or credentials to publishers or durable state.

| Command | Purpose |
| --- | --- |
| `check` | Read live sources once, queue changes, retry pending delivery. launchd runs this every minute. |
| `status [--json]` | Inspect saved metadata without polling or mutation. JSON includes per-source success/error timestamps. |
| `send-current` | Send both live account meters to ntfy without moving reset baselines. |
| `test-notification [--rule ID]` | Send an explicitly labeled test through all enabled channels, or through one rule's channels at its priority. |
| `configure-ntfy`, `enable-ntfy` | Configure/enable the existing private delivery adapter. |
| `serve [--port N]` | Run the notification portal on 127.0.0.1 (the web LaunchAgent runs this). |

Environment overrides for isolated verification:
`CODEX_LIMIT_WATCH_STATE_DIR`, `CODEX_LIMIT_WATCH_NTFY_CONFIG`,
`CODEX_LIMIT_WATCH_RULES`, `CODEX_LIMIT_WATCH_CODEX`, and
`CODEX_LIMIT_WATCH_LIBEXEC`.

```bash
python3 -B _scripts/test-codex-limit-watch.py
python3 -B _scripts/test-local-config.py
plutil -lint STOWED/codex-limit-watch/Library/LaunchAgents/com.kvams.codex-limit-watch.plist
plutil -lint STOWED/codex-limit-watch/Library/LaunchAgents/com.kvams.codex-limit-watch.web.plist
shellcheck STOWED/codex-limit-watch/.local/bin/codex-limit-watch _scripts/stowfile.sh
bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md
git diff --check
```

The regression suite covers source normalization, fractional usage, scheduled
and ad hoc resets, malformed data, migration, independent provider failures,
queue persistence and per-channel retries, native authentication initialization,
news deduplication, banked-reset thresholds and stale-reminder cancellation,
forecast validity and cancellation, advisory caps, rate-limit backoff, secret handling,
rules validation, file permissions and revisions, `would_send`, quiet-hours
holds across the DST change, rule priorities, the sent-alert log and its
rotation, `upcoming()`, the portal API's origin, host, Tailscale-login, conflict
and rate-limit checks, preview parity with `would_send`, the absence of the
ntfy topic from every response, and installed copies of the watcher and portal
running outside the checkout. Live checks must separately
verify actual account access, launchd scheduling, and notification submission.
A real reboot, sleep/wake cycle, provider-triggered reset, or physical-iPhone
notification is a distinct verification boundary.

## Notification portal

`com.kvams.codex-limit-watch.web` keeps `codex-limit-watch serve` running on
`http://127.0.0.1:8779/`. On a desktop browser, `/` is **Horizon**: seven days of
logged alerts and seven days of scheduled ones (expiry reminders and resets of
windows in use) on one timeline, with each rule's settings beside the selected
alert. `/settings` is **Settings**: every rule, delivery switch and quiet hours on
one sheet. Both screens edit one draft; nothing changes until **Save** (or ⌘S),
and until then Horizon and the last-7-days count preview the draft. On a phone
(700 px or narrower), `/` is **Pocket**: meters, the next notification, a noise
preset (Essential, Balanced, Everything, with last week's count for each), and
one sheet per rule. Pocket saves switches and presets immediately with Undo, and
saves a sheet when it closes.

The portal reads `state.json`, `watch.log` and `delivered.jsonl`, and writes
only `rules.json`. Sends from it are labeled tests. It never shows the ntfy
topic or token (only a masked form) and never edits `ntfy.json`.

### iPhone access

The server listens on loopback only. To reach it from the iPhone over your
tailnet, add a private route and tell the portal the exact origin and your
Tailscale login, like Later's web server:

```bash
tailscale serve status
tailscale serve --bg --https=8779 http://127.0.0.1:8779
install -m 600 /dev/null ~/.config/codex-limit-watch/portal.json
cat > ~/.config/codex-limit-watch/portal.json <<'JSON'
{"allowedOrigins": ["https://YOUR-MAC.YOUR-TAILNET.ts.net:8779"], "tailscaleUser": "you@example.com"}
JSON
launchctl kickstart -k "gui/$(id -u)/com.kvams.codex-limit-watch.web"
```

Proxied requests must carry that exact host and the `Tailscale-User-Login`
header Tailscale adds for your login; any other host or Origin gets 403.
Changes also require a same-origin JSON request with the portal's
`X-Limit-Watch` header. `portal.json` is local and untracked (0600, no
symlink); `serve --allowed-origin … --tailscale-user …` overrides it.

### Checking against ntfy

`python3 _scripts/check-limit-watch-ntfy-parity.py` compares the portal's last
12 hours of sent alerts with ntfy.sh's message cache for your topic. It reads
the topic from `ntfy.json` and never prints it. It becomes meaningful 12 hours
after the first alert is logged.
