# 08: Evaluate disposable Linux tasks on Containers

Category: enhancement
Status: needs-triage
State: open
Priority: P2 — when a disposable Linux workload is useful
Owner: dotfiles agent tooling; Privmask owns any sanitized export integration
Created: 2026-10-03
Depends on: A synthetic Linux task, baseline runner, and bounded budget

## Analysis

The Containers announcement describes new scheduling, runtime image/size choice,
and filesystem snapshots in public beta. Published startup improvements are
vendor or external benchmark evidence, not measured performance for this workflow.
Snapshots preserve files rather than live memory/processes, depend on the image
version, and expire after 30 days without a restoring use. Durable file backup
and re-execution remain necessary.

The adjacent 2026-09-24 disclosure describes residual disk data exposed across
tenants. Cloudflare reports completed remediation/cleanup and no malicious
exploitation in available telemetry. Review that evidence before choosing a
sensitive workload. Begin with synthetic files and no private mapping material.

## Action items

1. Select a disposable Linux evaluation or build task and measure its current
   startup, total runtime, cost, and recovery steps.
2. Review current isolation documentation and the incident's remediation; specify
   allowed inputs, credentials, network needs, durable outputs, and cleanup.
3. Pin an image and compare cold/warm startup, total task time, resource usage,
   and failed-start behavior on the smallest suitable instance.
4. Test file snapshot/restore, process restart, image-version mismatch, and the
   documented expiry behavior. Mark expiry untested if not exercised directly.
5. Verify durable output retrieval and independent backup before disposal.
   Account for storage, invocation, runtime, and maintenance costs.
6. Document adopt/defer/reject and any separate Privmask handoff for sanitized exports.

## Acceptance criteria

- [ ] The report measures the actual chosen workload against a named baseline.
- [ ] Inputs remain synthetic; private mappings and original protected files stay local.
- [ ] Recovery distinguishes files from process state and records image/expiry limits.
- [ ] Output recovery works independently of an expiring snapshot.
- [ ] Cleanup, failure handling, actual cost, and elapsed timing are recorded.
- [ ] The decision states that Linux evidence does not cover Xcode or Apple device work.

## Sources

- [Containers release](https://blog.cloudflare.com/faster-agent-sandboxes/).
- [Snapshot docs](https://developers.cloudflare.com/containers/guides/snapshots/).
- [Cross-tenant incident report](https://blog.cloudflare.com/containers-cross-tenant-vulnerability/).

## Comments
