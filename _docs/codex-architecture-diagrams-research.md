# Codex architecture-diagram workflow research

Checked against primary documentation on 2026-07-30. This is the source record
for applying Daniel Vaughan's
[Codex architecture-diagram workflow](https://codex.danielvaughan.com/2026/05/13/codex-cli-architecture-diagrams-mermaid-c4-plantuml-source-code-visualisation/)
to this repository and for packaging the method so it can be reused elsewhere.

## Recommendation

Adopt the article's central pattern—inspect source, generate diagram-as-code,
validate it, and review it beside the code—but use a smaller first version:

1. Keep one scoped architecture view in a Markdown document with an inline
   Mermaid block. Borrow C4's discipline of choosing a single abstraction level
   without claiming that a configuration-delivery flowchart is a formal C4
   container diagram. GitHub renders Mermaid only when the source is in a fenced
   `mermaid` code block, and the C4 model says that system-context and container
   diagrams are sufficient for most teams.
   [GitHub diagram documentation](https://docs.github.com/en/get-started/writing-on-github/working-with-advanced-formatting/creating-diagrams),
   [C4 diagram guidance](https://c4model.com/diagrams)
2. Put the reusable discovery, evidence, generation, and validation workflow in
   a checked-in Markdown template. Put only repository-specific diagram scope
   and style rules in the repository's `AGENTS.md`. If repeated use later
   justifies automation, the same workflow can be promoted into a skill; OpenAI
   documents skills as the authoring format for reusable workflows and
   `AGENTS.md` as durable project guidance loaded before Codex works.
   [OpenAI skill documentation](https://developers.openai.com/codex/skills),
   [OpenAI `AGENTS.md` documentation](https://developers.openai.com/codex/guides/agents-md)
3. Treat the generated diagram as a reviewable source-based model, not as
   runtime telemetry. Every node and non-obvious edge should name the tracked
   file or directory that supports it, and a human should review architectural
   meaning after syntax validation.

Do not add Structurizr, PlantUML, a rendering service, hooks, or CI-driven
self-commits to the first implementation. They are valid later options, but the
current repository can express its useful architecture in one Mermaid view and
does not need four C4 levels; the C4 model explicitly recommends using only the
levels that add value.
[C4 diagram guidance](https://c4model.com/diagrams)

## What is verified from the article

- `codex exec` is the supported non-interactive interface for scripts and CI.
  Current flags include `--sandbox workspace-write`, `--ignore-user-config`,
  `--output-schema`, `--output-last-message`/`-o`, and the `resume` subcommand.
  [OpenAI non-interactive-mode documentation](https://developers.openai.com/codex/noninteractive),
  [OpenAI CLI reference](https://developers.openai.com/codex/cli/reference)
- `AGENTS.md` is an appropriate place for stable repository conventions. Codex
  builds an instruction chain from global guidance and project files from the
  repository root down to the working directory, with closer files later in the
  chain.
  [OpenAI `AGENTS.md` documentation](https://developers.openai.com/codex/guides/agents-md)
- Mermaid CLI takes a Mermaid definition as input and produces SVG, PNG, or PDF;
  the documented SVG form is `mmdc -i input.mmd -o output.svg`.
  [official Mermaid CLI repository](https://github.com/mermaid-js/mermaid-cli)
- C4-PlantUML supplies C4-specific macros for system-context, container,
  component, dynamic, and deployment views. It can load a remote include on
  every render, use a local copy, or use PlantUML's bundled C4 standard-library
  files.
  [official C4-PlantUML repository](https://github.com/plantuml-stdlib/C4-PlantUML)
- Structurizr DSL provides model-scoped context, container, and component views;
  for example, a component view is scoped to a container and includes that
  container's components plus directly connected elements.
  [Structurizr DSL language reference](https://docs.structurizr.com/dsl/language)

## Corrections before implementation

The article is a useful design sketch, but several copied examples should not
be used literally.

| Article example                                                                           | Current verified form                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| ----------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `codex install skill schup/likec4`, with Structurizr DSL as its output                    | Current Codex documentation describes `$skill-installer` for curated or repository-hosted skills and `.agents/skills` for checked-in repository skills. It does not document `codex install skill`. LikeC4's official tooling uses `npx skills add https://likec4.dev/`, and LikeC4 documents its own `.likec4`/`.c4` DSL rather than Structurizr DSL. [OpenAI skill documentation](https://developers.openai.com/codex/skills), [LikeC4 AI tooling](https://likec4.dev/tooling/ai-tools/), [LikeC4 DSL introduction](https://likec4.dev/dsl/intro/) |
| `openai/setup-codex@v1` followed by a shell `codex exec` step                             | The official action is `openai/codex-action@v1`; it installs Codex, starts a Responses API proxy when an API key is supplied, and runs `codex exec` with configured permissions. [OpenAI Codex GitHub Action documentation](https://developers.openai.com/codex/github-action)                                                                                                                                                                                                                                                                       |
| A shell `for` loop that backgrounds multiple `codex exec` processes is “subagent fan-out” | Those are independent concurrent CLI processes, not Codex subagents. Codex subagents are named agents configured under `[agents]` and delegated to from a Codex session. Any shell batch should separately bound concurrency, isolate outputs, and aggregate failures. [OpenAI subagent documentation](https://developers.openai.com/codex/subagents)                                                                                                                                                                                                |
| The sample `--output-schema` is ready for strict structured output                        | The command is current, but Structured Outputs requires object schemas to set `additionalProperties: false` and requires every field in `properties`; optional values are represented with a nullable type. [OpenAI non-interactive-mode documentation](https://developers.openai.com/codex/noninteractive), [OpenAI Structured Outputs guide](https://developers.openai.com/api/docs/guides/structured-outputs)                                                                                                                                     |
| A flat `[[hooks]]` table with `event = "PostToolUse"`                                     | Current inline TOML uses `[[hooks.PostToolUse]]` and nested `[[hooks.PostToolUse.hooks]]`, or an equivalent `.codex/hooks.json`. Project hooks load only for trusted repositories and non-managed command hooks require review and trust. [OpenAI hooks documentation](https://developers.openai.com/codex/hooks)                                                                                                                                                                                                                                    |
| Hook data read from `$CODEX_TOOL_ARGS`                                                    | Command hooks receive one JSON object on standard input. `PostToolUse` exposes fields including `tool_name`, `tool_input`, and `tool_response`. [OpenAI hooks documentation](https://developers.openai.com/codex/hooks)                                                                                                                                                                                                                                                                                                                              |
| A `PostToolUse` result of `{"status":"deny",...}` prevents the bad file write             | Current `PostToolUse` feedback uses `decision: "block"` (or exit code 2), and it cannot undo a tool's already-completed side effects. It replaces the model-visible result with feedback so Codex can repair the file. [OpenAI hooks documentation](https://developers.openai.com/codex/hooks)                                                                                                                                                                                                                                                       |
| `java -jar plantuml.jar -checkonly ...`                                                   | Current PlantUML command-line documentation uses `--check-syntax` for a syntax-only CI pass; `--check-before-run` prechecks all inputs before generation. [PlantUML command-line documentation](https://plantuml.com/command-line)                                                                                                                                                                                                                                                                                                                   |
| Raw `.mmd` files “render natively” on GitHub                                              | GitHub documents rendering Mermaid placed in fenced `mermaid` blocks in Issues, Discussions, pull requests, wikis, and Markdown files. A standalone source file is still useful for CLI rendering, but it is not the documented inline-rendering path. [GitHub diagram documentation](https://docs.github.com/en/get-started/writing-on-github/working-with-advanced-formatting/creating-diagrams)                                                                                                                                                   |
| Mermaid CLI renders “without a browser”                                                   | Mermaid CLI is headless, but its package depends on Puppeteer/Chromium. The official npx form uses `npx -p @mermaid-js/mermaid-cli mmdc ...` because the package and executable have different names. [official Mermaid CLI repository](https://github.com/mermaid-js/mermaid-cli), [official package metadata](https://github.com/mermaid-js/mermaid-cli/blob/master/package.json)                                                                                                                                                                  |
| Remote `master` C4-PlantUML includes as a default                                         | C4-PlantUML documents that the remote include requires Internet access on every render and offers local or bundled-standard-library forms. A reproducible repository should therefore use a pinned/local form if it adopts PlantUML. [official C4-PlantUML repository](https://github.com/plantuml-stdlib/C4-PlantUML)                                                                                                                                                                                                                               |

The model-routing examples in the article are not necessary to the workflow.
If automation later needs a model override, the current CLI provides
`--model`/`-m`; leaving the model unpinned lets the active Codex configuration
choose it.
[OpenAI CLI reference](https://developers.openai.com/codex/cli/reference)

Formal C4 terms should retain their documented meaning: a container is a
separately runnable/deployable application or data store, while a component is
a cohesive group of functionality behind a well-defined interface. A generic
directory, source module, provisioning tool, or deployment node should not be
renamed a C4 container merely to fill a diagram level.
[C4 container abstraction](https://c4model.com/abstractions/container),
[C4 component abstraction](https://c4model.com/abstractions/component)

## Appropriate diagram for this repository

The main architecture is configuration delivery, not a service mesh:

- `_scripts/stowfile.sh` applies named packages under `STOWED/` to `$HOME`,
  pre-creates machine-local target directories for Codex rules, agent skills,
  Bash Guard, and OpenCode, then refreshes the `agents` package.
  [tracked Stow script](../_scripts/stowfile.sh)
- The `agents` package contains the managed Codex configuration, hooks, rules,
  skills, and Bash Guard implementation that Stow exposes under the user's
  home-directory configuration paths.
  [tracked Codex config](../STOWED/agents/.codex/config.toml),
  [tracked hook configuration](../STOWED/agents/.codex/hooks.json),
  [tracked Bash Guard](../STOWED/agents/.local/share/bash-guard/bash-guard.sh)
- Homebrew package state and macOS preferences are separate host-setup paths,
  represented by `homebrew/Brewfile`, the Brewfile scripts, and `macos/macos.sh`.
  [tracked Brewfile](../homebrew/Brewfile),
  [tracked Brewfile installer](../_scripts/brewfile-install.sh),
  [tracked macOS settings script](../macos/macos.sh)
- `.codex/environments/environment.toml` is a project-local Codex worktree
  environment. Its setup checks prerequisites without installing packages or
  mutating the host, and its actions expose status and Bash Guard validation.
  [tracked environment definition](../.codex/environments/environment.toml),
  [environment operating note](codex-worktree-environments.md)
- Hetzner scripts are a separate, operator-run remote-host hardening flow and
  should appear as an external/optional boundary rather than as part of local
  Stow installation.
  [Hetzner script directory](../_scripts/hetzner-vps/),
  [Hetzner runbook](hetzner-vps-hardening-checklist.md)

The first diagram should therefore be one top-down Mermaid flowchart with these
boundaries:

1. **Repository sources:** Stow packages, host-setup sources, project Codex
   environment, and remote-host runbooks/scripts.
2. **Delivery mechanisms:** GNU Stow, Brewfile scripts/Homebrew, macOS settings
   script, Codex managed-worktree setup/actions, and manual Hetzner operations.
3. **Targets:** `$HOME`, Homebrew state, macOS preferences, isolated Codex
   worktrees, and the separately operated VPS.

Show the `agents` package one level deeper than other Stow packages because it
has meaningful internal trust boundaries (Codex config/hooks/rules/skills and
Bash Guard). Collapse ordinary shell/editor/tool packages into one grouped node
unless a future decision needs their internal detail.

## Reusable template contract

Start with a portable Markdown template rather than a new framework. If the
workflow is used often enough to warrant agent-native discovery, OpenAI defines
skills as packages of instructions, resources, and optional scripts for a
task-specific workflow. A repository-local skill lives under `.agents/skills`;
a user-level skill under `$HOME/.agents/skills` is available across
repositories.
[OpenAI skill documentation](https://developers.openai.com/codex/skills)

The workflow should require:

1. **Discover:** inspect `AGENTS.md`, tracked files, entry points, dependency
   manifests, deployment/infrastructure definitions, and existing docs. Do not
   infer services merely from directory names.
2. **Choose scope:** select exactly one abstraction level and audience before
   drawing. Start with C4 context or container; add component/code views only
   when they answer a separate question.
   [C4 diagram guidance](https://c4model.com/diagrams)
3. **Build an evidence ledger:** map every node and non-obvious relationship to
   a source file, manifest, or explicit user-provided fact. Mark unresolved
   relationships as unknown rather than drawing them as established.
4. **Generate:** prefer a fenced Mermaid block in Markdown when GitHub-native
   viewing is the goal; use `.mmd` only when a standalone renderer input is
   intentionally required.
   [GitHub diagram documentation](https://docs.github.com/en/get-started/writing-on-github/working-with-advanced-formatting/creating-diagrams),
   [official Mermaid CLI repository](https://github.com/mermaid-js/mermaid-cli)
5. **Validate:** render Mermaid source to a temporary SVG with `mmdc`, or run
   PlantUML with `--check-syntax` if that format was explicitly chosen. If the
   renderer is unavailable, report validation as unavailable; do not claim that
   visual or syntax validation passed.
   [official Mermaid CLI repository](https://github.com/mermaid-js/mermaid-cli),
   [PlantUML command-line documentation](https://plantuml.com/command-line)
6. **Review:** compare the diagram back to its evidence ledger, check that it
   does not mix abstraction levels, and have a human confirm names, boundaries,
   and relationship semantics before publication.

Suggested template fields are: purpose, audience, abstraction level, included
paths, excluded paths, external systems, canonical output path, evidence for
each node/edge, validation command/result, reviewer, and last-reviewed commit.

## Automation, if it becomes worthwhile

After the diagram structure is stable, a local or scheduled refresh can use:

```sh
codex exec \
  --sandbox workspace-write \
  --ignore-user-config \
  "Regenerate the documented architecture diagram from tracked repository evidence. Preserve its scope and styling, cite every node and edge, validate it, and do not change unrelated files."
```

Those flags are current: `workspace-write` is the least sandbox that permits
repository edits, and `--ignore-user-config` skips `$CODEX_HOME/config.toml`
while authentication still uses `CODEX_HOME`.
[OpenAI non-interactive-mode documentation](https://developers.openai.com/codex/noninteractive),
[OpenAI CLI reference](https://developers.openai.com/codex/cli/reference)

If downstream automation needs metadata, add `--output-schema` and `-o` rather
than parsing free-form progress. Codex documents JSON Schema-constrained final
responses and a separate final-message output file.
[OpenAI non-interactive-mode documentation](https://developers.openai.com/codex/noninteractive)

For GitHub Actions, use `openai/codex-action@v1`. OpenAI's secure reference
pattern gives the Codex job read-only repository permission, captures the diff
as an artifact, and moves write permission into a separate job that does not
receive the API key. The official guidance also warns against job-level API-key
environment variables in jobs that execute repository-controlled code.
[OpenAI Codex GitHub Action documentation](https://developers.openai.com/codex/github-action),
[OpenAI non-interactive-mode documentation](https://developers.openai.com/codex/noninteractive)

Prefer explicit validation in the skill or CI over a `PostToolUse` hook for the
first version. Hooks add a trust-review requirement, their tool coverage is a
guardrail rather than a complete enforcement boundary, and `PostToolUse` cannot
undo the file write it observes.
[OpenAI hooks documentation](https://developers.openai.com/codex/hooks)

## Stop/go gates

Proceed with publishing or automated refresh only when:

- every diagram element has repository or user-provided evidence;
- all elements belong to the declared abstraction level;
- syntax/render validation passed with a named tool and result; and
- a reviewer confirmed that the diagram describes intended architecture.

Stop and report the gap when evidence conflicts, the renderer is unavailable,
the requested scope would expose secrets or private endpoints, or the proposed
change would require installing a dependency, granting network access, or
adding a CI credential beyond the user's authorized scope.
