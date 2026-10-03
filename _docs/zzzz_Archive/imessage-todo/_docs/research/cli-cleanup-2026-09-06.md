# CLI cleanup and performance — 2026-09-06

**GO: fix complete duplicate reconciliation and measure startup stages.** The first
implementation targets `imessage-todo review`, the workflow used to capture the
saved links. A general CLI framework, language rewrite, or workbench redesign is
not justified by the evidence collected here.

This follows todo issues [#274](https://github.com/sethkvam/todo/issues/274),
[#299](https://github.com/sethkvam/todo/issues/299), and
[#262](https://github.com/sethkvam/todo/issues/262). Their source links and earlier
summaries are in [the opportunity review](../../../../research/todo-x-opportunities-2026-09-06.md).
The issues were refreshed for this pass; direct X retrieval was unavailable.
The implementation decisions below come from inspected code and measurements.

## Applied design

The previous duplicate scan ran a repository preflight followed by
`gh issue list --state all --limit 1000`. That contradicted the review's complete
reconciliation requirement. A capture beyond that limit could become creatable
again. This defect is conditional on backlog size; it was not observed as an
actual duplicate in the user's current repository.

The replacement uses one `gh api graphql --paginate --slurp` invocation, with
100 issues per page, both open and closed issues, and only the reconciliation
fields (`url` and `body`). GitHub CLI owns cursor traversal. Python rejects API
errors, invalid nodes, and an unfinished pagination chain before the picker.
The GraphQL collection excludes pull requests. Ascending creation order avoids
new issues shifting earlier page boundaries; this is not a transactional snapshot
against concurrent edits or another importing machine.

This removes the redundant review-time preflight; `doctor` retains its explicit
access check. Local approval, receipt persistence, source-marker deduplication,
URL overrides, and failure recovery remain in their existing owners. No new
cache, remote writes, background jobs, or persistent timing files were added.

[GitHub CLI pagination documentation](https://cli.github.com/manual/gh_api)
describes the cursor variable, page information, and slurped response shape used
by the query.

The optional `review --timings` flag prints three fixed labels and elapsed
seconds to stderr:

- `remote-reconciliation`: destination reads and duplicate indexing.
- `message-discovery`: selected Messages query and local filtering.
- `candidate-preparation`: extraction, consolidation, decisions, and sorting.

Timings exclude configuration/state initialization, interactive selection,
confirmation, and issue creation. A failed stage still reports duration; its
error remains authoritative. Timing output includes no message text, URL, source
identifier, credential, or remote response. Default output remains unchanged.

## Evidence

The existing 42 fixture tests passed before new regressions were added. All 46
now pass in 0.138 seconds, including:

- A source match in issue 1,001 remains non-creatable across eleven fixture pages.
- Partial pages, API errors, missing repository data, and malformed nodes fail.
- Empty repositories and null issue bodies remain valid.
- Timings are opt-in, cover failed stages, and preserve no-write dry-run behavior.

Wrapper help exposes the new option, and `git diff --check` passes. The active
wrapper loads the managed source. No real Messages database was accessed.

### Live remote comparison

Three alternating before/after read-only runs used the actual `sethkvam/todo`
repository on this Mac. The old implementation came from the pre-edit source at
commit `6d8c426`. Both versions produced exactly matching source-marker and URL
maps: 290 markers and 230 extracted URLs. These counts are indexes, not issue
counts. Only aggregate results were printed.

| Scan | Run 1 | Run 2 | Run 3 | Median |
| --- | ---: | ---: | ---: | ---: |
| Before | 2.752s | 2.515s | 2.853s | 2.752s |
| After | 2.032s | 3.027s | 1.984s | 2.032s |

The observed median was 0.720 seconds lower (26%), but one new run was slower.
This small network-dependent sample is not a guaranteed speedup or an end-to-end
review benchmark. The durable changes are complete pagination and one fewer CLI
process invocation. Fetching more than 1,000 issues can correctly take longer
than the previous incomplete scan.

### Local preparation baseline

Five runs per case created synthetic `SourceMessage` values in memory with
`example.test` URLs, distinct source identifiers, equal timestamps, and notes.
The measured region includes `occurrence_candidates` and `prepare_candidates`
with empty local decisions and remote indexes. Fixture construction is excluded.
No Messages access, picker, state I/O, or network is included.

| Occurrences | Unique URLs, median | One repeated URL, median |
| --- | ---: | ---: |
| 100 | 1.47ms | 1.62ms |
| 1,000 | 15.95ms | 19.43ms |
| 5,000 | 80.02ms | 184.90ms |

Repeated tuple concatenation in consolidation has a scaling cost, but these
synthetic measurements do not establish a material delay in normal use. The
algorithm is unchanged in this batch.

## Next decision

Run a few normal no-write reviews in the terminal with Messages access:

```bash
imessage-todo review --dry-run --timings
```

Compare the three aggregate durations, keeping the selected conversations and
review window consistent. Use them to select the next bounded change:

| Candidate | Recommendation | Evidence needed |
| --- | --- | --- |
| Pagination and stage timings | GO; implemented | Passing regressions and live read-only reconciliation above |
| Repeated-URL consolidation | HOLD | Candidate preparation materially delays actual startup |
| Push date filtering into SQLite | HOLD | Discovery dominates; preserve mixed timestamp handling and coverage counters |
| Cache remote issue bodies | NO-GO in this batch | A freshness/recovery contract that still prevents duplicate creation |
| Parallelize GitHub reads and Messages discovery | HOLD | A meaningful benefit without weakening the remote-check-before-picker boundary |
| Workbench or language rewrite | NO-GO in this batch | A measured workflow problem not solved by the existing implementation |

The personal-Mac dry review remains the end-to-end check. Aggregate timings are
sufficient for the next design decision; private message contents are unnecessary.
