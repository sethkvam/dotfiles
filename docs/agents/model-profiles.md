# Codex model profiles

The machine default comes from the local `~/.codex/config.toml`. Setup seeds
missing files from `_templates/codex/config.toml` and preserves existing settings;
changing the seed does not change an installed machine's model or effort.
Named CLI profiles make stronger or cheaper model choices explicit without changing approvals, sandboxing,
hooks, plugins, network policy, or any other authority setting.

| Invocation | Model and effort | Use when |
| --- | --- | --- |
| `codex` | Local machine setting | Use the model selected on this machine |
| `codex --profile quick` | Luna / Low | Mechanical, reversible work with deterministic validation |
| `codex --profile build` | Terra / High | Substantive implementation with settled architecture and clear acceptance |
| `codex --profile deep` | Sol / XHigh | Ambiguous diagnosis, architecture, migrations, security, privacy, or expensive failure |
| `codex-lead` or `codex --profile astra-luna` | Astra / High; Luna / Medium workers | Bounded independent work under one lead; at most three concurrent workers |
| `codex --profile ultra` | Sol / Ultra | Lead-owned work with substantial independent workstreams |

## Base default

Set this machine's base model and effort in `~/.codex/config.toml`. Read its
`model` and `model_reasoning_effort` values for the current default rather than
copying the portable template over the live configuration.

After setup migration, the installed base config is a regular local file, so application writes and
machine-specific settings remain outside Git. `_templates/codex/config.toml`
tracks chosen initial defaults. Named profile files remain Stow links. The base applies
when a new task starts without an explicit profile or model selection; it does
not rewrite an already-running session or the named profile files.

Use Max only as an intentional one-off override for a critical review or
cutover. It is deliberately not a named profile:

```bash
codex --profile deep -c 'model_reasoning_effort="max"'
```

## Routing rules

- Preserve an explicitly selected session model. The rows above guide new task
  selection; choosing a skill does not require relaunching an Astra lead on Sol.
- Otherwise start with the default unless the task clearly matches another row.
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
mission. It launches `codex --profile astra-luna`: Astra/High leads, and generic
subagents default to Luna/Medium. The limit of three subagents excludes the lead.
The launcher does not invoke a skill automatically. Start a delegated mission
with:

```bash
codex-lead '$lead-dev-orchestrator Implement the requested feature.'
```

In Desktop, select Astra/High and invoke `$lead-dev-orchestrator`. Its explicit
spawn routing selects Luna for routine work and Astra for high-risk work and
independent review. The skill caps concurrency even without the CLI profile.
Neither a profile nor the skill can replace the model of an already-running
lead. Existing tasks and scheduled jobs retain their own settings.

The issue-workbench TUI always launches `deep` because a dispatch can implement,
publish, and open a draft pull request after its isolation and eligibility
gates. It still uses normal interactive approvals and never gains merge
authority from the profile.

## Astra/Luna evaluation

Adopt the model split from
[`donvito/codex-astra-luna-orchestrator`](https://github.com/donvito/codex-astra-luna-orchestrator/tree/b6fe51c90e548cf334b7be40fc36bbec97883df0),
reviewed on 2026-09-06, through the existing lead skill and a separate profile.
This is a local adaptation of the approach; no upstream installer or role files
are vendored. Keeping one delegation policy avoids competing skill triggers.

Luna suits narrow tasks whose results the lead can verify. Astra owns design,
integration, high-risk work, and review. Delegate only independently useful
work; a multi-file edit alone does not justify another agent. Upstream's broad
mandatory-delegation gate and six-worker default add overhead for small tasks.
Its README and TOML also disagree on reasoning defaults; this profile chooses
explicit values instead of relying on those examples.

The [official subagent guidance](https://learn.chatgpt.com/docs/agent-configuration/subagents)
supports bounded Luna tasks and cautions that delegation consumes additional
tokens. The [configuration reference](https://learn.chatgpt.com/docs/config-file/config-reference)
documents the default model, effort, and concurrency settings. Explicit spawn
choices override profile defaults. Lower total cost or faster completion is a
hypothesis to check on real work, not a measured result of installing a profile.

The base config, existing named profiles, permissions, and service tier are
unchanged. To return to the earlier CLI lead model, use `codex --profile deep`.
To undo adoption, revert the profile, launcher, and lead skill changes together.

Install the profile through the existing Stow package:

```bash
stow --dir="$PWD/STOWED" --target="$HOME" --no-folding --simulate agents
stow --dir="$PWD/STOWED" --target="$HOME" --no-folding agents
```

These files use the existing agents package and home-link provisioning path;
the repository architecture diagram's relationships remain unchanged.

## Validation

From the repository root, run:

```bash
python3 -B _scripts/test-issue-workbench-tui.py
bash _scripts/stowfile.sh --simulate
codex --profile quick debug prompt-input "configuration smoke" >/dev/null
codex --profile build debug prompt-input "configuration smoke" >/dev/null
codex --profile deep debug prompt-input "configuration smoke" >/dev/null
codex --profile ultra debug prompt-input "configuration smoke" >/dev/null
codex --profile astra-luna debug prompt-input "configuration smoke" >/dev/null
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

Repeat with `build`, `deep`, `ultra`, and `astra-luna`. A no-op proves the lead
model path only. To verify delegation, run a bounded task and inspect successful
spawn events for Luna/Medium workers and Astra/High review. Prompt rendering and
TOML parsing alone do not prove worker execution or model routing at runtime.

Local adoption checks on 2026-09-06 with Codex CLI 0.153.4 passed: profile TOML
parsing, skill validation, launcher shell syntax, seven Stow tests, and the
installed launcher's prompt rendering. A read-only, ephemeral `astra-luna` run
passed `--strict-config` and returned `PROFILE_OK` from Astra/High. The Stow
installation added only the new profile link. Generic worker-default routing
and performance remain unmeasured by these checks.
