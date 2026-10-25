# 05: Live verification on the host

Category: enhancement
Status: ready-for-human
State: open
Created: 2026-10-25

Steps the agent sandbox cannot perform: it cannot write `~/.config`,
`~/.local` or `~/Library/LaunchAgents`, run `launchctl` or the Tailscale CLI,
or observe the physical iPhone.

## Acceptance criteria

- [ ] Install and start both LaunchAgents on the host.
- [ ] Add the portal's `tailscale serve` route and `portal.json`; the phone URL
      loads Pocket.
- [ ] Set "Next reset time changed" to Low in Settings; `codex-limit-watch status
      --json` shows priority 2; the rule's test arrives silently in the iPhone
      notification drawer.
- [ ] After 12 hours of logging, `_scripts/check-limit-watch-ntfy-parity.py`
      reports a match.

## Comments

- 2026-10-25: Baseline before install. `_scripts/check-limit-watch-ntfy-parity.py`
  ran against the live topic in 0.5s: 0 alerts logged, 5 in the ntfy cache,
  exit 1. Expected, because the installed watcher predates the sent-alert log.
  Rerun 12 hours after installing.
