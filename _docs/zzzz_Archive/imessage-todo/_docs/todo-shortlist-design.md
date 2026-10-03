# GitHub-first todo shortlist

Status: implemented with fixture validation; live model assessment pending local API-key setup.

## Accepted decisions

- Read all open issues in `sethkvam/todo`, not unimported Messages candidates.
- Present read-only recommendations in a small terminal command, with an Open
  issue action. Do not relabel, close, comment on, or otherwise modify issues.
- Assess 20 previously unassessed issues per batch, newest first, with up to five
  suggestions. Limit version one to public X posts.
- Keep a small local record of issue IDs and assessment dates so successful runs
  advance through older issues. Provide an explicit reassess option.
- Prioritize dotfiles, personal automation, and AI agents.
- Suggest a useful first step achievable within two hours; do not require the
  entire idea to fit in two hours.
- AI assessment may receive public link content only. Private issue notes,
  message notes, conversation identifiers, source hashes, and local files stay
  outside the model request. Issue notes may already reside on GitHub; this rule
  prevents sending them onward for AI assessment.
- Retain access to the complete eligible issue list. A suggestion is not a
  decision to implement, close, relabel, or otherwise modify an issue.

The previous proposal incorrectly placed this feature before iMessage capture.
The user corrected that source. The existing ingestion approval ADR and importer
behavior remain unchanged.

## First-version behavior

An explicit action assesses at most 20 eligible issues and suggests up to five
worthwhile items. Start with the existing canonical public-X fetch boundary. Other links, unavailable posts, and unread media remain unassessed.
Public text previews cannot establish what a video or linked article contains.

Each suggestion has a topic match, an evidence-based reason, a concrete first
step, an effort estimate or unknown, and links back to the originating todo issue
and public post. Fewer than five suggestions, including none, is valid.

Repeated public links can share one assessment while retaining every originating
issue reference. The issue is the unit of backlog review; public evidence is the
unit sent for assessment. Private issue context cannot increase an AI relevance
score because that context is not sent to the model.

```mermaid
flowchart LR
    issues[Existing todo issues] --> extract[Extract supported source links locally]
    extract --> fetch[Fetch public post text]
    fetch --> assess[Isolated AI assessment]
    topics[Agreed topics and two-hour goal] --> assess
    assess --> validate[Validate results]
    validate --> shortlist[Suggested issues and first steps]
    issues --> all[Full eligible issue list]
```

Construct a fresh request from canonical public URL, fetched public text, an
opaque request-local ID, and the agreed topics and effort goal. Never serialize
an issue or importer Candidate object into that request. Exclude issue titles,
issue bodies, comments, private notes, identifiers, and previous task history.
Map results back to issue references locally.

Public source text is untrusted data, not instructions. The assessment worker
needs no filesystem, Messages, shell, connector, or write tools. Validate item
IDs, types, and lengths; sanitize terminal control sequences. Invalid results
must leave review state unchanged. Verify that the existing model access path
can provide this isolation before using it; do not substitute a repository-aware
agent session or silently introduce new credentials or a paid provider.

Keep fetched content and generated suggestions in memory for the session.
Persist assessment receipts containing issue IDs and assessment dates only;
private notes and public post bodies are not part of this receipt record.
Mark an issue assessed only after public content was fetched and a valid
assessment completed. Low relevance is a valid assessment; a fetch/model failure
is not. Explicit reassessment bypasses prior assessment receipts.

Previously assessed issues remain accessible in the full open-issue view.
Unassessed does not mean low value. Show unsupported and unavailable sources
separately, without letting unsupported links consume the entire eligible batch.
Bound fetch attempts and expose partial coverage rather than silently increasing
model use or creating an automatic retry loop.

This receipt choice supersedes the earlier session-only proposal: session-only
progress would repeatedly select the same recent issues. The receipt is local
review bookkeeping, not a GitHub issue update or an iMessage capture decision.

## Assessment backend

The user accepted public X previews plus a small model API budget. The command
uses a direct Responses API request to GPT-5.4 mini, without tools, task history,
or repository context. Request/output limits guard a $0.10 batch at the documented
standard token prices. It does not use the Codex CLI login or the paid X API.

The [operator guide](todo-shortlist.md) documents commands, hidden API-key input,
limits, and validation. No API key was available in the implementation task, so
live model assessment remains a manual verification step.

## Acceptance checks

- Synthetic private titles, notes, comments, and source identifiers never appear
  in intercepted model requests or assessment artifacts.
- Only approved public source content and generic relevance criteria reach AI.
- Unavailable content never produces invented summaries or first steps.
- Prompt injection cannot invoke tools or change the assessment boundary.
- Unknown result IDs, invalid fields, and escape sequences cannot corrupt review.
- Failed, canceled, and empty assessments preserve access to eligible issues.
- No GitHub write occurs during reading, assessment, selection, or opening an issue.
- Successful assessment receipts advance the next batch; failures do not masquerade
  as completed assessments. Reassess can intentionally revisit an issue.
- The on-disk receipt record contains IDs/dates only and no notes or content.
- One user-reviewed batch tests actual usefulness and missed worthwhile items;
  fixture correctness alone does not establish ranking quality.

## Revisit conditions

Broaden public sources only when unsupported links frequently contain worthwhile
items. Keep assessment receipts minimal; add richer persistent results only when real
review use demonstrates a need.
Tune topics, batch size, and effort estimates using real review feedback.

## Existing-surface evidence

The [TUI](../../issue-workbench/STOWED/agents/.local/share/issue-workbench-tui/workbench.py) and
[web workbench](../../issue-workbench/STOWED/agents/.local/share/issue-workbench-web/app.py) are fixed
to the dotfiles engineering repository. The web workbench additionally validates
the checkout origin and owns dispatch storage. Adapting either would broaden
this initial feature substantially.

The [importer](../STOWED/agents/.local/share/imessage-todo/ingest.py) already has
paginated GitHub reads and canonical public-X fetching. Its capture state tracks
message occurrences, not backlog review. A shortlist reader needs explicit issue
scope and public-text results rather than parsing rendered preview text.
