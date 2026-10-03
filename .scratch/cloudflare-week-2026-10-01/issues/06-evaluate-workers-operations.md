# 06: Evaluate cf and Workers Issues for a hosted service

Category: enhancement
Status: needs-triage
State: open
Priority: P2 — when a Workers service needs operation
Owner: dotfiles agent tooling; deployed service owns production changes
Created: 2026-10-03
Depends on: A selected nonproduction Worker and a meaningful baseline workflow

## Analysis

The cf CLI offers Cloudflare-wide API discovery, typed configuration, and JSON
output. Workers Issues groups failures and can forward diagnostic context.
The review found Issues free during beta for all Workers accounts, with
Wrangler 4.134.0+ required for its documented setup and new-traffic coverage
rather than historical backfill.

The proposed workflow is failure → reproduction → proposed patch → human review
→ deployment → verification. The launch names Claude Code, Cursor, Devin, and
generic webhooks; integration with the established Codex coordinator needs a
webhook path. Workers telemetry does not automatically cover native apps or
arbitrary Hetzner processes. Wrangler need not be replaced.

## Action items

1. Choose a small Worker and record time and manual steps from failure detection
   to a useful patch under the current workflow.
2. Refresh cf/Issues documentation and installed version compatibility. Identify
   the minimum API permissions and the exact nonproduction target.
3. Inspect cf discovery/JSON output with read-only commands before any mutation.
4. Generate one controlled failure and trace its grouped issue and webhook.
   Scope diagnostic payloads to necessary data and verify webhook authentication.
5. Have the coordinator reproduce the failure and prepare a reviewed patch;
   define deduplication, retry behavior, and handling for incomplete diagnostics.
6. After review, exercise the nonproduction deploy/verify path and compare elapsed
   time, false positives, and operator effort with the baseline.

## Acceptance criteria

- [ ] A reproducible nonproduction failure creates the expected issue from new traffic.
- [ ] The handoff contains enough diagnostic context to reproduce the failure.
- [ ] Duplicate events and untrusted payload content cannot cause repeated deployments.
- [ ] Human review remains explicit before deployment; the target and result are recorded.
- [ ] A timed comparison supports adoption or deferral for the selected Worker.
- [ ] The result records version, beta limits, costs, and which services remain uncovered.

## Sources

- [cf launch](https://blog.cloudflare.com/cloudflare-cf-cli-launch/).
- [Issues launch](https://blog.cloudflare.com/real-time-issue-detection/).
- [Workers Issues docs](https://developers.cloudflare.com/workers/observability/issues/).

## Comments
