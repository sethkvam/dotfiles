# Codex model profiles

The base model lives in the Git-backed Codex config. Portable templates use Astra/XHigh.
Named CLI profiles make stronger or cheaper model choices explicit without changing approvals, sandboxing,
hooks, plugins, network policy, or any other authority setting.

| Invocation | Model and effort | Use when |
| --- | --- | --- |
| `codex` | Tracked setting (template: Astra / XHigh) | Use the model selected on this machine |
| `codex --profile quick` | Luna / Low | Mechanical, reversible work with deterministic validation |
| `codex --profile build` | Terra / High | Substantive implementation with settled architecture and clear acceptance |
| `codex-lead` or `codex --profile deep` | Sol / XHigh | Ambiguous diagnosis, architecture, migrations, security, privacy, or expensive failure |
| `codex --profile ultra` | Sol / Ultra | Lead-owned work with substantial independent workstreams |

## Base default

Set this machine's base model in `~/.codex/config.toml`:

```toml
model = "gpt-6-astra"
model_reasoning_effort = "xhigh"
```

The installed file links to `STOWED/agents/.codex/config.toml`, so edits remain
visible to Git. `_templates/codex/config.toml` is a portable reference for another
machine. Named profile files remain Stow links. The base applies
when a new task starts without an explicit profile or model selection; it does
not rewrite an already-running session or the named profile files.

Use Max only as an intentional one-off override for a critical review or
cutover. It is deliberately not a named profile:

```bash
codex --profile deep -c 'model_reasoning_effort="max"'
```

## Routing rules

- Start with the default unless the task clearly matches another row.
- Use `quick` only when the result is easy to verify and cheap to reverse.
- Use `build` when the desired behavior and integration seams are already
  settled.
- Use `deep` when deciding the correct change is harder than making it, or when
  a mistake crosses a data, privacy, security, deployment, or recovery boundary.
- Use `ultra` only when at least two independent workstreams can make useful
  progress under one integration owner. A narrow bug or shared-file change does
  not qualify.
- Escalate explicitly when a task outgrows its starting profile. Do not weaken
  safety boundaries to compensate for a cheaper model.

## Where profiles apply

Profile files are CLI configuration layers under `~/.codex`. Codex Desktop
uses the base model by default; choose another model and effort in the thread
controls when needed. Scheduled tasks keep their own explicit model and effort
and must not depend on the interactive default.

The `codex-lead` command is the canonical CLI entry point for a lead-developer
mission. It is a thin launcher for `codex --profile deep`: it starts Sol/XHigh
but does not grant additional authority or invoke a skill automatically. Invoke
`lead-dev-orchestrator` when the mission actually needs multi-agent delivery.

The issue-workbench TUI always launches `deep` because a dispatch can implement,
publish, and open a draft pull request after its isolation and eligibility
gates. It still uses normal interactive approvals and never gains merge
authority from the profile.

## Validation

From the repository root, run:

```bash
python3 -B _scripts/test-issue-workbench-tui.py
bash _scripts/stowfile.sh --simulate
codex --profile quick debug prompt-input "configuration smoke" >/dev/null
codex --profile build debug prompt-input "configuration smoke" >/dev/null
codex --profile deep debug prompt-input "configuration smoke" >/dev/null
codex --profile ultra debug prompt-input "configuration smoke" >/dev/null
codex-lead debug prompt-input "configuration smoke" >/dev/null
git diff --check
```

`debug prompt-input` is a supported runtime path for `--profile`; `doctor` is
not. These checks prove that each profile is installed and parseable without
making an inference request. For release acceptance, also run one ephemeral,
strict-config no-op per profile to prove account availability and the complete
execution path:

```bash
codex exec --strict-config --profile quick --ephemeral \
  "Reply exactly PROFILE_OK. Do not use tools, inspect files, or delegate."
```

Repeat with `build`, `deep`, and `ultra`.
