# Skill mechanics

The skill-specific branch of [`writing-for-agents`](SKILL.md): what changes when the document is a skill — frontmatter, the invocation choice, and router skills. Everything else about writing it is the universal reference in `SKILL.md`.

## Invocation

Separate discovery wording from the host's invocation policy. A concise
`description` explains the workflow and its meaningful trigger branches; keep it
even for an explicitly invoked skill so the user can identify what it does.

For Codex, automatic selection is enabled by default. Preserve the existing
policy, and keep new skills automatically discoverable unless the user requests
explicit-only invocation. Configure that choice in `agents/openai.yaml`:

```yaml
policy:
  allow_implicit_invocation: false
```

This prevents implicit selection while preserving explicit `$skill-name` use.
Keep unrelated UI metadata and dependencies intact. For current host semantics,
consult the [Codex skill documentation](https://learn.chatgpt.com/docs/build-skills).
Other clients may use different settings; verify their supported mechanism rather
than treating a frontmatter flag as portable.

Shared reference that another workflow must consult should be an ordinary linked
file, or an available automatically discoverable skill. A pointer does not change
the target skill's invocation policy or grant permission to run its workflow.

## Splitting by invocation

The invocation cut of splitting (the sequence cut lives in `SKILL.md`): split off a model-invoked skill when you have a distinct leading word that should trigger it on its own — a trigger word you actually use in your prompts — or another skill must reach it. You pay context load for the new always-loaded description, so that independent reach has to be worth it.

## Router skills

Use a **router skill** when several substantial workflows share a real entry point.
It should identify the relevant branch without loading every branch. Respect each
target's invocation policy; references needed automatically belong in accessible
supporting files. A short, single-purpose skill does not need another router.
