# 14: Define adoption triggers for agent tooling previews

Category: enhancement
Status: needs-triage
State: open
Priority: P3 — optional watchlist
Owner: dotfiles agent tooling evaluation
Created: 2026-10-03
Depends on: A concrete requirement matching one of the candidates below

## Analysis and triggers

| Candidate | Research snapshot | Trigger for an evaluation |
| --- | --- | --- |
| Artifacts | Open beta for Workers Paid; bindings, repository events, builds, jurisdiction controls, and metrics | A real Git-backed agent workspace product that needs this integration. |
| KV Instant | Private beta; fast global replication; different storage/write costs | A service needs read-heavy global configuration with a measured freshness requirement. |
| Managed Cloudflare OS | Waitlist; existing open-source self-deploy option predates the week | A shared organizational workspace need exceeds the current local agent setup. |
| Kitesurf | Beta with WebMCP, Browser Run, terminal rendering; open source still promised | Public-page extraction or agent interaction is a measured bottleneck. |
| Native Rust in Workers | Experimental Emscripten/wasm-bindgen path; Tokio integration still developing | A specific Rust library needs Workers deployment and supported targets cannot meet the need. |

## Action items

1. Identify whether any trigger exists. Record defer decisions for candidates
   without a current workload rather than installing them for exploration alone.
2. Refresh access, licensing, compatibility, limits, pricing, and export/exit paths
   for the selected candidate. Treat waitlists and promised features precisely.
3. Define one disposable spike and compare the existing tool on the same task.
4. For Artifacts, assess repository/secret boundaries and check the announced
   2026-10-15 billing date before any sustained use.
5. For Kitesurf, measure extraction correctness and failures on public pages;
   retain real-browser acceptance checks in browsers the product's users run.
6. For Rust, check the exact libraries and targets; preserve Privmask's local
   ownership unless its product decision explicitly changes.

## Acceptance criteria

- [ ] Each candidate has a workload-based trigger or explicit defer rationale.
- [ ] Selected candidates have current availability and compatibility evidence.
- [ ] A proposed spike has a baseline, success criteria, data boundary, and cost limit.
- [ ] Kitesurf is not represented as complete browser QA or already open source.
- [ ] Hosted workspaces and Rust deployment do not silently move private workflows off device.
- [ ] Results route any product implementation to its owning repository.

## Sources

- [Artifacts](https://blog.cloudflare.com/next-git-platform-on-cloudflare/).
- [KV Instant](https://blog.cloudflare.com/workers-kv-instant/).
- [Managed Cloudflare OS](https://blog.cloudflare.com/managed-cloudflare-os/).
- [Kitesurf](https://blog.cloudflare.com/kitesurf-update/).
- [Rust Workers preview](https://blog.cloudflare.com/rust-workers-emscripten-target/).

## Comments
