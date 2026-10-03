# 05: Scope a Later public-corpus AI Search evaluation

Category: enhancement
Status: needs-triage
State: open
Priority: P2 — only for a demonstrated retrieval gap
Owner: dotfiles handoff; Later owns search and data-boundary decisions
Created: 2026-10-03
Depends on: A concrete failed-search use case and an approved evaluation corpus

## Analysis

AI Search GA adds managed hybrid retrieval, image embeddings, and PDF OCR.
The review recorded 5M ingestion tokens, 10 GB-month storage, 1,000 semantic
queries, and 1,000 full-text queries in monthly included usage. Billing was due
to begin 2026-11-01; generation and query rewriting can incur separate charges.
Docs distinguish 10 MiB OCR-enabled PDFs from 4 MiB PDFs without OCR.

A hosted index is a new outbound-data design. Public URLs and corpus membership
can reveal reading interests. The existing public-summary contract does not
cover exporting the private library. Compare with the current local search,
including any newer indexing work, before proposing a service.

## Action items

1. Identify the exact retrieval failures and inspect the current local baseline.
2. Select a separate public corpus and specify every outbound field, retention,
   deletion process, account boundary, and access control before ingesting it.
3. Label relevant results for 20 realistic queries, including semantic wording,
   exact terms, image/PDF questions, and deliberately unanswerable requests.
4. Choose ranking/coverage and latency targets in advance. Compare baseline and
   AI Search results without confounding retrieval with optional generation.
5. Measure ingestion/update latency, freshness, citations/source fidelity, query
   cost, storage, rewriting, and model charges; test corpus deletion.
6. Produce a Later handoff only if a useful improvement outweighs cost and the
   new data boundary. Otherwise document the local baseline and defer.

## Acceptance criteria

- [ ] The plan names the baseline and has 20 queries with expected relevant items.
- [ ] Only the explicitly selected corpus reaches the service; private library
      metadata, notes, Messages, and local text remain excluded.
- [ ] The report distinguishes retrieval quality from generated-answer quality.
- [ ] The evaluation accounts for stale results, no-answer cases, file limits,
      access boundaries, and deletion.
- [ ] Pricing and availability are refreshed before use, including post-beta charges.
- [ ] A result report supports an owning-repository ticket or defer decision.

## Sources

- [AI Search launch](https://blog.cloudflare.com/ai-search-ga/).
- [Official limits and pricing](https://developers.cloudflare.com/ai-search/platform/limits-pricing/).
- [Thread privacy and retrieval analysis](../research.md).

## Comments
