# Commit message inference

Use one fresh, read-only subagent to summarize only the requested commit scope.

## Worker

Spawn the worker with:

- in Codex: model `gpt-5.6-luna`, reasoning effort `low`;
- in Claude Code: the `Agent` tool with model `haiku`;
- in other agents: no worker; ask the user for the exact message;
- no inherited conversation turns (`fork_turns="none"` where supported);
- a read-only mandate: inspect without editing, staging, committing, or pushing.

This is a narrow, repeatable summarization task. Keep it on the small model; a model failure is a reason to request a message from the user, not to spend the main model on a replacement summary.

Give the worker the repository root and exactly one intended scope: all changes, tracked changes, staged changes, or the selected paths. Use this prompt:

```text
Create a commit subject for the requested Git scope.

Repository: <absolute repository root>
Scope: <all | tracked | staged | exact path list>

Inspect only that scope plus recent commit subjects for local style. Start with
file names and status. Do not open credential-shaped files such as .env files,
private keys, credential stores, or auth configuration; return
BLOCKED_SENSITIVE_PATH if the scope contains one. Do not modify repository
state. Return exactly one line:

MESSAGE: <imperative subject>

Follow the `pr-writing` subject rules: start with a capitalized imperative
verb, use no prefix or trailing period, and keep the complete subject at 50
characters or fewer. Describe the dominant user-visible or engineering outcome
without speculation. Return NO_CHANGES if the requested scope has no changes.
```

## Accept the result

- `MESSAGE: ...`: strip the prefix, apply the `pr-writing` skill, and pass the accepted message to `--message`.
- `NO_CHANGES`: report that there is nothing in the requested scope and leave Git state unchanged.
- `BLOCKED_SENSITIVE_PATH`: stop before staging and report the safety refusal.
- Any other output: ask the same worker once for the required one-line format. If it still fails or the requested model is unavailable, ask the user for the exact message.

Never replace the small-model worker with the current parent model. An explicit user message always wins and skips inference entirely.
