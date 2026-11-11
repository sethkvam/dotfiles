---
name: fable-prompt
description: Write or audit a prompt for a big, long-running Claude Fable 5.2 (or Mythos 5.2) project, applying Anthropic's Fable 5.2 prompting guidance. Use when drafting a system prompt, task brief, or agent harness prompt for Fable 5.2; when porting a prompt, skill, or memory file written for Fable 5.1 or Opus 5.5; or when a Fable 5.2 agent stops early, goes silent, over-delegates, asks for needless approvals, or patches code instead of restructuring it.
---

Build a Fable 5.2 prompt for a big project by assembling tested **blocks** onto a clear project brief, then auditing out the instructions that misfire on this model. Source: Anthropic's [Prompting Claude Fable 5.2](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-fable-5-2). The verbatim blocks and the evidence behind each live in [`BLOCKS.md`](BLOCKS.md); read it before step 3.

Fable 5.2 follows instructions *literally and closely*. Every sentence you add is a behavior you will get, including side effects and cautions you did not mean as rules. Write each line as the exact behavior you want, with its scope.

## 1. Gather the project facts

Collect these answers from the user's request, the repo, and any existing prompt. Ask (AskUserQuestion) only for the ones you cannot infer:

- **Goal and done state**: what finished looks like, as something checkable (tests pass, report delivered, all N items migrated).
- **Ownership**: does the agent own the code and may restructure it, or should it make minimal changes to someone else's code?
- **Audience**: is a human watching live (interactive), or will they return for the result (async/unattended)?
- **Risky actions**: which exact actions need a human go-ahead (deploys, deletes, prod data, messages to outsiders)?
- **Delegation**: does the harness offer subagents, and do existing prompts or skills push delegation?
- **Carried-over text**: is there an existing system prompt, skill, agent file, memory, or notes being reused?
- **Reader of the final report**: who reads the handoff, and how much context do they have?

Done when every item has an answer or an explicit "not applicable".

## 2. Pick effort

Recommend an effort setting alongside the prompt. Effort is an API setting, not prompt text: instructions to "think less" do not work on Fable 5.2 at `medium` and above.

| Level | Use for |
|---|---|
| `low` | well-specified tasks, high-volume subagents, quick back-and-forth |
| `medium` | interactive coding, chat, everyday knowledge work |
| `high` (default) | hard coding, research, agentic work, long unattended runs |
| `xhigh` | hardest long coding/agentic work, only where evals show a gain |
| `max` | ceiling measurement, open-ended science/maths; slow and costly |

For big projects, start at `high`. A common split: plan and iterate at `medium`, then raise effort for the long unattended run. At `low`/`medium`, the Finish block (step 3) is required for agentic work. Effort barely changes reply length; control length in the prompt.

## 3. Assemble the prompt

Write the prompt in this order. Sections 1–3 are the project brief you write; sections 4+ are blocks from [`BLOCKS.md`](BLOCKS.md), included when the matching condition holds.

1. **Role and goal**: one paragraph on what the project is and why it matters.
2. **Context**: the repo, data, tools, and constraints the agent needs. Point to files rather than pasting them.
3. **Done criteria and verification**: the checkable done state from step 1, and how the agent proves it (commands to run, outputs to compare). Name the *exact* actions that need a go-ahead, with the reason.
4. **Ownership block**: include when the agent owns the code and you want structural improvement. Omit when the user wants minimal change; a scope rule elsewhere does not cancel it.
5. **Finish block**: include for any multistep agentic work; required at `low`/`medium`.
6. **Progress block**: the opening-line/updates/recap block when a human watches live; the one-line fallback when the harness cannot inject reminders.
7. **No-approval list**: name routine steps that need no go-ahead (for example retries of idempotent calls) when the prompt or memory holds "never" rules or a reviewer's stop conditions.
8. **Subagent guidance**: include only when the harness invites delegation and the model over-delegates. Lead with cost.
9. **Report block**: include when someone reads a final report or handoff.

Done when every included block is justified by a step-1 answer, and every omitted block has a reason.

## 4. Audit against Fable 5.2 failure modes

Check the draft and any carried-over text. Each line below is a rewrite to apply, not a warning to paste into the prompt:

- **Approval rules** name exact actions. Write the exception into the rule itself ("get a go-ahead before X; once given, proceed"), not on a separate line.
- **Absolute rules** ("never retry", "stop at the first error") carry their scope and reason, or go. Delete stale cautions from memory and notes.
- **"Think less" / "answer directly without deliberating"** lines are removed; lower effort instead.
- **Token budgets written into the prompt** are removed; test without them.
- **"Treat earlier answers as done"** lines (from the Opus 5.5 guide) are removed where you want the model to catch its own earlier mistakes.
- **Instructions to write reasoning into the response** are removed; they trigger `reasoning_extraction` refusals. Use `thinking.display: "summarized"` to read reasoning.
- **Rigid style limits** ("20 words or fewer per sentence") are removed; they make prose choppy.
- **Standing delegation pushes** in system prompts, skills, and agent files are trimmed if the run should delegate less.
- **Continue messages** in the plan say what to do ("Yes, run the migration on staging"), not "go".

Done when every item is checked against the draft and carried-over text.

## 5. Deliver

Give the user:

1. The finished prompt in one fenced block, ready to paste.
2. Recommended effort, and any mid-run effort change.
3. Harness notes that apply (from the Harness section of [`BLOCKS.md`](BLOCKS.md)): `thinking.display`, silence reminders, append-only history.
4. What to watch on the first long run (early stops, silence, over-delegation, needless approvals, patching instead of restructuring), and the expected cost of included blocks (Finish ≈ +30% output tokens, Progress ≈ +20%, Ownership ≈ 1.5×). Add one block at a time and measure.
5. If the prompt changes an existing conversation's system prompt: start a new conversation, or put the change in the newest turn. Editing earlier turns invalidates preserved thinking and can return a 400.
