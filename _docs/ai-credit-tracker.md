# Local AI credit tracker

`ai-credits` estimates the work account's remaining Codex allowance from native
metadata already written on one Mac. It covers Codex CLI, Codex Desktop, and
OpenCode without wrapping those tools or retaining conversation content.

The number is deliberately labeled as an estimate. It is not the provider's
account meter, and it becomes partial whenever source history, schema, model,
tier, or token semantics cannot be established locally.

Only usage exposed by native metadata on this Mac can be counted. Cloud-only
tasks, GitHub-hosted reviews, activity on another machine, or image/tool usage
that produces no local token event remains outside the estimate.

## What ships

- `ai-credits status` for a detailed terminal view;
- `ai-credits status --compact` for tmux;
- `ai-credits status --json` as the stable local integration seam;
- an optional 30-second SwiftBar plugin;
- once-per-window macOS notifications at approximately 250, 100, 50, and zero
  credits remaining;
- a versioned rate card and a machine-local SQLite usage ledger;
- explicit source verification, window correction, replay, and calibration
  commands.

There is no daemon. A status, doctor, rebuild, verification, or calibration
command refreshes the ledger incrementally. The tmux integration disables
notifications; SwiftBar or an interactive status command can deliver them.

Notchy can consume `ai-credits status --json` through a separately validated
publisher. No direct Notchy adapter ships because its public loopback API does
not document a stable payload or framing contract.

## Privacy boundary

The collector reads these native sources:

- `~/.codex/sessions/**/*.jsonl` and
  `~/.codex/archived_sessions/**/*.jsonl`;
- `~/.local/share/opencode/opencode.db` in SQLite read-only mode.

For OpenCode, the SQL query projects only IDs, timestamps, provider/model/tier,
completion state, and token counters with `json_extract`. Python never receives
the complete message JSON.

The ledger stores only:

- source and native event IDs;
- event time, model, service tier, and token counters;
- calculated credits, rate-card version, and calibration factor;
- hashed source-file keys and byte cursors;
- verification, health, notification, and calibration state.

It never stores prompts, responses, message content, tool output, filenames,
source paths, or raw native records. The ledger lives at
`~/.local/state/ai-credits/ledger.sqlite3`; its containing directory is created
with mode `0700`.

## Install on the work Mac

Preflight requires Python 3.11 or newer, GNU Stow, and a local Codex install.
OpenCode and SwiftBar are optional.

```bash
python3 --version
stow --version
```

From the dotfiles checkout:

```bash
cd ~/.dotfiles/STOWED
stow --target="$HOME" --verbose ai-credits
hash -r
ai-credits doctor
ai-credits status
```

The repository Stow runner also includes the `ai-credits` package for a full
machine setup. It does not install Python, SwiftBar, OpenCode, or other host
dependencies.

Reload the existing tmux server after pulling the updated tmux configuration:

```bash
tmux source-file ~/.tmux.conf
```

The right side of the tmux status line updates every 15 seconds. If
`ai-credits` is absent or fails, tmux stays usable and omits the estimate.

## Enable SwiftBar explicitly

Install SwiftBar through the work Mac's normal software process, then choose
this existing folder as its plugin directory:

```text
~/.local/share/ai-credits/swiftbar
```

The shipped `ai-credits.30s.sh` plugin is executable and refreshes every 30
seconds. The Stow package does not launch SwiftBar or change its settings.

## First-run validation gates

The source adapters ship fail-visible. Synthetic tests establish the parser and
privacy behavior, but each populated work-account surface remains an
**Unverified source** until its smoke test is completed on the work Mac.

Start with:

```bash
codex login status
ai-credits doctor
ai-credits status --json | jq '{sources, unpriced}'
```

The `unpriced` object groups recent failures by reason, model, and source using
metadata that is safe to keep locally.

Confirm that Codex and OpenCode are authenticated to the work ChatGPT
workspace. API-key usage follows API billing and must not be mixed into this
allowance estimate.

For each Codex surface:

1. Record its event count from the JSON status.
2. Run one small, completed model turn in Codex CLI or Codex Desktop.
3. Refresh status and confirm that only the expected source count increased.
4. Check `ai-credits doctor` for schema or pricing warnings.
5. Mark that source verified:

```bash
ai-credits verify-source codex-cli
ai-credits verify-source codex-desktop
```

If a real Codex source omits the tier and that work-account turn was definitely
Standard mode, record the reviewed fallback explicitly:

```bash
ai-credits verify-source codex-cli --default-tier default
ai-credits verify-source codex-desktop --default-tier default
```

For OpenCode, run one small completed OpenAI turn without tools, then confirm
that the OpenCode event count increased once. Select cache semantics only after
comparing that populated record with the provider counters:

- `included`: `tokens.input` includes cached input and `tokens.cache.read` is a
  subset;
- `separate`: `tokens.input` is uncached input and `tokens.cache.read` is
  additional.

For example, after confirming Standard tier and included-cache semantics:

```bash
ai-credits verify-source opencode \
  --default-tier default \
  --cache-mode included
```

Until then, OpenCode records stay unpriced instead of receiving an assumed
cost. Re-run `ai-credits doctor` after all three source gates.

## Reading the estimate

The current rate card uses the standard token-based ChatGPT Business,
Enterprise, and Edu credit rates published in the official
[Codex pricing guide](https://learn.chatgpt.com/docs/pricing) and the Fast-mode
multipliers in the official
[Speed guide](https://learn.chatgpt.com/docs/agent-configuration/speed).
Codex persists public Fast mode as the internal `priority` request tier, so the
rate card maps both names to the same documented multiplier.

OpenAI notes that a small subset of Enterprise customers remains on a legacy
rate card. If the work workspace is one of them, replace the tracked rate card
with the administrator-provided rates, a new version, and the real effective
date before trusting the estimate.

The calculation for each supported event is:

```text
((input - cached input) × input rate
 + cached input × cached-input rate
 + output × output rate)
÷ 1,000,000
× service-tier multiplier
× accepted calibration factor
```

Reasoning tokens are diagnostic metadata already included in output tokens;
they are not counted a second time. An unknown model or tier, invalid counter,
nonzero cache-write counter, incomplete OpenCode message, missing provider,
unsupported schema, or pre-rate-card event stays visibly unpriced or is
reported as source-health drift.

The allowance window begins at the first priced usage event and lasts 168
hours. When a later event occurs at or after that boundary, it anchors the next
window. The 4,000-credit calendar-month figure is informational only.

Compact views use:

- `≈` for a complete local estimate;
- `≤` when the displayed remainder is only an upper bound because coverage is
  partial or usage is unpriced.

## Corrections and calibration

If the inferred allowance-window anchor is wrong, set a reviewed UTC or
offset-aware ISO-8601 timestamp:

```bash
ai-credits reset-at 2026-08-10T09:30:00-07:00
```

Use `now` only at a known reset boundary:

```bash
ai-credits reset-at now
```

If the provider actually cuts off the account at 1,000 credits, record the
observation:

```bash
ai-credits calibrate exhausted
ai-credits calibrate list
```

The first command proposes a factor but does not apply it. Review the estimate
and then accept the named calibration ID:

```bash
ai-credits calibrate accept 1
```

Accepted factors apply only to events from the following allowance window
onward, and never before acceptance if the review is delayed. Historical
estimates are preserved. Each proposed factor uses usage before calibration,
so accepting another calibration replaces the previous absolute multiplier.

## Rate-card changes and rebuilds

Never edit rates under an existing version. Change both `version` and
`effective_date` in
`STOWED/ai-credits/.config/ai-credits/rates.toml`. The ledger snapshots each
version and refuses changed content under a previously imported version.

After a collector change or repaired native source, replay all available native
metadata:

```bash
ai-credits rebuild
```

After updating from the initial collector, rebuild once to remove duplicate
Codex token snapshots and clear default tiers previously stored as native
metadata. Rebuild requires the original local logs; it preserves reviewed
configuration and accepted calibrations.

Rebuild clears collected usage and cursors, not the versioned rate cards,
source-verification decisions, notifications, window override, or accepted
calibrations.

## Stop/go and rollback

Stop and leave the source unverified if `doctor` reports schema drift, if one
native turn produces an unexplained event delta, or if model/tier/cache
semantics cannot be confirmed. `status --json` remains safe for debugging
because it exposes only aggregates and metadata health.

Temporarily remove the tmux readout without editing files:

```bash
tmux set -g status-right ''
```

Unstow the command and SwiftBar plugin from the work Mac:

```bash
cd ~/.dotfiles/STOWED
stow -D --target="$HOME" ai-credits
```

This does not delete the machine-local ledger. To start over recoverably, move
the state directory aside and let the next command rebuild from native history:

```bash
mv ~/.local/state/ai-credits \
  ~/.local/state/ai-credits.backup-$(date +%Y%m%d-%H%M%S)
ai-credits status
```

Do this only while no `ai-credits` process is running.
