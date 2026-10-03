# Todo shortlist

`todo-shortlist` reviews existing open issues in `sethkvam/todo`. It suggests
public X posts relevant to dotfiles, personal automation, or AI agents, with a
useful first step estimated at two hours or less. It never updates GitHub issues
or reads Messages. The importer remains a separate capture workflow.

## Run

The agents Stow package supplies the command. Python 3.11+ and authenticated `gh`
are required. No Python packages, X login, paid X API, or Codex task are needed.

```bash
todo-shortlist list
todo-shortlist assess --dry-run
todo-shortlist assess --ask-key
```

`list` shows all open issues without X or model calls. `assess --dry-run` reads
GitHub and fetches public previews, but makes no model request or state write.
`--ask-key` prompts for an OpenAI API key with hidden terminal input and keeps it
in process memory only. Alternatively, supply `OPENAI_API_KEY` through your local
secret manager. Do not paste a key into an agent conversation or commit it.
API access needs its own funded OpenAI API project; a ChatGPT subscription does
not provide API credits. Use the [API platform](https://platform.openai.com/) to
create and manage that project and key yourself.

An assessment considers up to 20 previously unassessed issues, newest first,
and shows up to five suggested public sources. Repeated source links share an
assessment and show all associated issue numbers. Every suggestion includes a
reason, a first step, an estimated duration, a supporting excerpt, and links.
In an interactive terminal, enter `all`, `open 123`, or `quit`. The full list
includes this session's assessment reasons. Generated results are not saved.

To intentionally revisit an open issue:

```bash
todo-shortlist assess --ask-key --reassess 300
# Repeat --reassess for additional issue numbers, up to the 20-issue batch.
```

Only issues with one distinct canonical public X source qualify in version one.
Other sources and issues containing multiple X sources stay visible as unassessed.
Public preview failures stay unassessed too. Each run tries at most 40 fetches;
partial coverage is shown. Persistent failures can recur on the next run; use
explicit reassessment to reach a particular older issue. There is no silent retry
loop. Previews can be truncated and do not include video or linked-article content.

## Public-only assessment boundary

GitHub titles and bodies are read locally to display issues and extract links.
They are never serialized into the model request. The request contains only
canonical public URLs, fetched public text, random request-local IDs, the three
topic names, and the two-hour criterion. Query strings, issue numbers, notes,
comments, source hashes, and previous conversation history are excluded.

The code calls the OpenAI Responses API directly with no tools, no conversation
reference, and `store: false`. The model has no shell, connector, repository,
Messages, or file access. Standard provider data handling still applies;
`store: false` is not a claim of zero provider retention. Public text is untrusted
input. Output IDs and fields are checked, supporting excerpts must occur in the
supplied text, and terminal control characters are removed before display.
Model relevance judgments and effort estimates still need human judgment.

Only successful assessments create local receipts in
`~/.local/state/todo-shortlist/assessments.json`. The mode-0600 file is a mapping
from issue number to assessment timestamp; it contains no post text, titles,
notes, or generated suggestions. A lock prevents overlapping assessment runs.
A low-relevance result counts as assessed. Failures, invalid results, refusals,
and canceled calls do not create successful receipts. An in-flight request may
still incur charges after a timeout or cancellation; there are no automatic retries.

## Cost controls

The fixed model is `gpt-5.4-mini-2026-03-17`, with reasoning disabled. As checked
2026-09-06, standard prices are $0.75/million input tokens and $4.50/million output
tokens. The command rejects requests over 60,000 encoded bytes, caps output at
6,000 tokens, and checks a conservative input-byte bound plus a 4,096-token margin
against $0.10 before sending its single request. This is a token-price guard at
the documented rates, not a provider-enforced dollar cap; price changes require
updating the constants. Configure provider spending controls too.

For illustration, 10,000 input and 3,000 output tokens cost about $0.021. A run
can cost more or less. X public previews use the existing unauthenticated oEmbed
endpoint, not the separately billed X post-read API.

Sources: [model pricing](https://developers.openai.com/api/docs/models/gpt-5.4-mini),
[structured outputs](https://developers.openai.com/api/docs/guides/structured-outputs),
[X oEmbed](https://docs.x.com/x-for-websites/oembed-api).

## Validation and limits

```bash
python3 -B _scripts/test-todo-shortlist.py
python3 -B _scripts/test-imessage-todo-ingest.py
```

Fixtures cover private-data exclusion, budget rejection, pagination, batch
advancement, reassessment, shared links, receipt contents, malformed results,
refusals, failures, and opt-in hidden key input. The existing importer preview
behavior is preserved. The 11 shortlist tests and 49 importer tests pass. Live
read-only preflight found 624 open issues and fetched 20 public posts for 20
eligible issues in 6.34 seconds; request sizing passed without calling the model
or recording receipts. The launcher symlinks and architecture diagram validate.

Live model assessment and subjective ranking quality
require a funded API key and a user-reviewed batch. No API key was available to
the implementation task, so these remain unverified.

The [design record](todo-shortlist-design.md) explains the agreed scope. The CLI
and model request use ordinary Python code; no new skill or agent framework is
involved.


## SQLite inbox mode

`todo-shortlist --local list` reads approved active local items without a model call.
`todo-shortlist --local assess --dry-run` checks the next public-preview batch.
Explicit `assess` retains the existing model budget and batch limits. Local receipts
are UUID/date pairs in `assessed-local.json`, separate from legacy `assessments.json`.
Only canonical public X URLs, fetched public text, and ephemeral request IDs enter
the model payload. Local UUIDs, private URL query parameters, titles, notes and labels
remain local. Missing/unsupported links stay unassessed.

Translate old dates only after reviewing an explicit JSON issue-number-to-canonical-URL
map and the imported local `external_url` associations:

```bash
todo-shortlist --local --translate-legacy --legacy-map /PRIVATE/PATH/map.json list
```

Translation includes mappings for done/archived/promoted items, preserves the old file,
and merges into local receipts under the assessment lock. Ordinary assessment and list
remain active-only. See [migration/cutover](imessage-todo-inbox-operations.md).
