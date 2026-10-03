# 11: Measure JavaScript friction before a toolchain change

Category: enhancement
Status: needs-triage
State: open
Priority: P3 — conditional tooling watchlist
Owner: dotfiles evaluation; selected JavaScript repository owns implementation
Created: 2026-10-03
Depends on: A measured check bottleneck or an actual Next.js portability requirement

## Analysis

Vite+ 1.0 and the broader VoidZero update may improve JavaScript checks.
The announcement covers multiple months of work, so it is not a claim that
every component shipped during this review window. Vinext 1.0 offers a Vite path
for compatible Next.js applications; Cache Components support was limited.

Native Swift, Godot, and small scripts do not benefit merely from adopting a
JavaScript framework. Select a repository where build/test latency or deployment
portability is already a problem.

## Action items

1. Record current check/build durations and configuration maintenance in a real
   JavaScript repository, or document the specific Next.js portability need.
2. Inspect supported extensions to existing tooling before proposing replacement.
3. Refresh compatibility for versions, plugins, rendering, caching, routing, and
   deployment targets actually used by that repository.
4. Define a disposable comparison with unchanged application behavior and meaningful
   existing checks; measure cold/warm timing and migration effort.
5. Prepare a scoped owning-repository handoff only when evidence shows benefit.

## Acceptance criteria

- [ ] The baseline records an actual bottleneck or portability requirement.
- [ ] The proposal covers the application's used features and known support gaps.
- [ ] Measurements compare equivalent work and include maintenance/migration costs.
- [ ] A handoff or explicit defer decision prevents an unmotivated framework migration.

## Sources

- [VoidZero and Vite+ update](https://blog.cloudflare.com/voidzero-update/).
- [Vinext 1.0](https://blog.cloudflare.com/vinext-nextjs-on-vite/).

## Comments
