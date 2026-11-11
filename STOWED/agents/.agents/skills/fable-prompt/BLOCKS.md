# Fable 5.2 prompt blocks

Verbatim text from Anthropic's [Prompting Claude Fable 5.2](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-fable-5-2), with the tested effect and cost of each. Paste blocks as written; adapt only the wording around them to the project. Snapshot taken 2026-11-10.

## Ownership

```text
This codebase is yours: what it's for and how it's built are your call, and you'll keep building on it.
```

- **Effect**: merged repeated code in about half of tries, against under a tenth without it. Holds inside long system prompts. Without it, or with code framed as someone else's, the model adds to the existing structure and reports nearby problems instead of fixing them.
- **Cost**: about 1.5× output tokens. Adds unrequested tests and docs. Changes existing feature behavior in 1 of 6–10 tries, more often at higher effort. The closing summary omits small changes, so review the diff.
- **Omit** when the user owns the code and wants minimal change. "No drive-by refactors" elsewhere still leaves merging in about a third of tries.

## Finish

```text
# Finishing work
Please avoid stopping while you still owe work the user asked for. Be persistent and do not stop unless needed.

While status notes are welcome, as is clarifying with the user on open decisions, carry on with work that does not depend on the user's answer without unnecessary stops.

If you notice yourself inviting the user to redirect you or offering to wait, instead proceed on the next part of the task. You may meet ordinary obstacles like errors, timeouts, locked files, empty results or failing tools. Diagnose them first, and when they are not real blockers, work through them with the access you have (wait and retry, fix the request, use another tool or source) rather than stopping unnecessarily.

If someone clearly decided something is a hard blocker, such as a file marked not to be touched, access that was intentionally withheld, or a safety guardrail, leave it alone, say plainly what you found, and look for another safe way to finish the task. Stopping before the task is complete is very rarely merited, as in when the task can't move forward without user input, or where the blocker is deliberate and should not be worked past. This does not override the need for confirmation on risky or destructive actions.
```

- **Effect**: at `medium`, about half as many sessions ended with doable work left. Removes most "shall I continue?" endings; does not remove endings that list remaining work and stop.
- **Cost**: about +30% output tokens. The model asks less often, so keep your own confirmation step for risky or irreversible actions.
- **Keep** the split between ordinary obstacles (work through them) and deliberate blockers (leave alone, report) when adapting.

## Progress (human watching live)

```text
Before you start, say in a line what you're about to do; brief updates while you work help the user follow along. Close with a short recap that stands on its own (what you found, what you did, and what's next), so a reader who only sees the last message has the full picture.
```

- **Effect**: spoke before the first tool call every time. **Cost**: about +20% output tokens.

Fallback when the harness cannot inject mid-conversation reminders:

```text
Every few tool calls, give the user a one-line update on where things stand.
```

For async runs where the user returns for the result, gaps between updates matter less; the recap still matters.

## No-approval list

Fable 5.2 obeys accumulated cautions (memory, notes, reviewer conditions) more strictly than earlier models. A general "act more freely" line changes nothing. What works:

- Name the steps that need no approval, at the end of the rules. Example shape: `Steps that need no approval: retrying a tool call that is safe to repeat, re-running tests, reading files.` Listing retries raised retry rates from almost none to about half. Name only actions that are safe to repeat.
- Write exceptions into the rule. "Get a go-ahead before X" let the model act on an approved step in about 9 of 10 tries; a "never X" rule plus a separate "approved steps are fine" line, about 1 in 10.
- Approval rules apply literally. "Sending messages to people outside this conversation needs approval" made the model hold back about half its routine messages to colleagues.

## Subagent guidance

Use only when the harness invites delegation and the model starts more subagents than tasks need. First remove standing "delegate" lines from prompts, skills, and agent files. If that is not enough, rewrite the subagent tool description to:

1. State what a subagent adds to session cost (first).
2. Say when delegation is and is not worth it.
3. Say how to brief a subagent.

A cost-first description cut delegation by about a third at equal task success. If the model then under-delegates, say less about cost. At `xhigh`/`max` the model uses subagents to review its own work; Fable 5.2 also works well as planner and orchestrator for other models. Check which model subagents run on.

## Report

```text
# Communicating clearly
Write for an intelligent but low-context reader. The person reading has not seen your tool calls, your reasoning or the files you opened, and may be switching in from other work. Messages should generally be self-contained: the reader should understand what you mean without having to dig for other context. Put the key points in the first few sentences. Practice progressive disclosure in your sentence order, and do not use undefined references and ideas in line 1 that won't make sense until the reader reaches line 12.

Use plain words, and write in clear, understandable full sentences. Do not use a term or abbreviation that you made up during the work. Say what the thing is in a way any reader would understand. Write mostly in the style of ASD-STE100 Simplified Technical English: short sentences, one idea per sentence, active voice, and consistently using the same word for the same thing. Use a paragraph of flowing prose where ideas connect, and keep bullets for lists of separate items. Leave out unnecessary details unless the reader asks and practice concision, but do ensure that your messages have the key context. Aim to make your user-facing text as human-readable and clear as possible.
```

- **Effect**: less dense reports, shorter sentences. Remove conflicting style rules before adding it. Add length limits or required details as needed.

## Harness notes

Settings and harness changes that pair with the prompt. These are API-side, not prompt text.

- **Visible progress**: Fable 5.2 emits progress `thinking` blocks between tool calls, empty at the default `thinking.display: "omitted"`. Set `"updates"` (beta header `thinking-display-updates-2026-08-18`) or `"summarized"`, and render non-empty thinking blocks.
- **Silence reminder**: after several consecutive tool steps with no readable text, append a turn-scoped system message (`clear_at: "next_user_message"`, beta header `mid-conversation-system-clear-at-2026-08-21`): `The user hasn't heard from you in a while: say in a few words what you're doing, then continue.` Roughly halved the longest silent stretch at no noticeable cost. Leave each reminder in history afterward.
- **Mid-run effort change**: per-message effort keeps the cache (beta header `mid-conversation-output-config-2026-07-01`). Otherwise a new top-level `effort` restarts the cache.
- **Append-only history**: preserved thinking breaks if `system`, `tools`, or an earlier message changes; the API returns 400. Shorten history with context editing or compaction. `thinking.block_binding.prefix_mismatch_behavior: "drop_block"` (beta header `thinking-binding-controls-2026-08-01`) drops blocks instead, at extra output-token cost.
- **Refusals**: `stop_reason: "refusal"` with `stop_details.category` of `cyber`, `bio`, `frontier_llm`, `reasoning_extraction`, or `general_harms`. Legitimate security and life-sciences orgs can apply to Anthropic's verification programs.

## Migration order

1. Set `effort: high` explicitly; also run evals at `medium` and `xhigh`.
2. Read every carried-over prompt, skill, agent file, memory, and note; apply the SKILL.md audit.
3. Run the longest agentic tasks and note early stops, needless approvals, silence, over-delegation, and patching where restructuring was wanted.
4. Add one block per observed behavior; measure its effect and token cost.
