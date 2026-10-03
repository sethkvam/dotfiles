# 10: Require a real workload before a Basin or K2 spike

Category: enhancement
Status: needs-triage
State: open
Priority: P3 — optional data-platform watchlist
Owner: dotfiles evaluation; owning product or Fabric repository owns implementation
Created: 2026-10-03
Depends on: A new isolated analytics workload or multiple consumers requiring replay

## Analysis

Basin brings Pipelines, Catalog, and SQL together around Iceberg/R2 analytics.
K2 introduces durable event streams with independent consumers. The review
found K2 in public beta for Workers Paid, with an initial 10 GB limit and
unbilled beta use; Kafka-client compatibility remained roadmap work.

The fit is a new workload that benefits from object-store analytics or replay.
The research identified no need to migrate Fabric or replace Later's small local
SQLite store. An event platform is excessive for a simple job queue.

## Action items

1. Name the new workload, data sensitivity, volume, latency, retention, query
   patterns, and replay/consumer requirements; close as deferred if none exists.
2. Compare existing local/tenant tools and a simple queue with Basin or K2.
3. Refresh account requirements, limits, costs, API compatibility, and service
   status. Treat roadmap Kafka support as unavailable until documented otherwise.
4. If justified, propose a synthetic isolated spike measuring ingestion, querying
   or replay, duplicate handling, recovery, deletion, and total operating cost.
5. Route any resulting implementation to the owning repository. A Fabric handoff
   must retain its development deployment/evidence process and production boundary.

## Acceptance criteria

- [ ] The decision names a real workload or explicitly defers for lack of one.
- [ ] The comparison includes the simpler current option and governance requirements.
- [ ] A proposed spike has data limits, measurable outcomes, and an exit/export path.
- [ ] No existing Fabric or local library migration is implied by this evaluation.
- [ ] Any implementation handoff names its repository and required live validation.

## Sources

- [Basin GA](https://blog.cloudflare.com/cloudflare-basin/).
- [K2 beta](https://blog.cloudflare.com/cloudflare-k2-streams/).
- [Thread project-fit assessment](../research.md).

## Comments
