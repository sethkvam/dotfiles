# Repository architecture-diagram template

Use this starter when introducing source-backed architecture diagrams to
another repository. Start with one useful view. Add more C4 levels or automated
refresh only after the first view is stable and routinely maintained.

## 1. Choose the view before drawing

Fill in the contract first:

```text
Audience: <developers, operators, reviewers, or another group>
Decision supported: <what this view should make easier>
Abstraction: <system context, containers/deployables, components, or sequence>
Evidence paths: <source directories, manifests, IaC, API contracts>
External systems: <systems that must appear>
Excluded detail: <details intentionally omitted>
Known uncertainty: <runtime behavior or deployment state source cannot prove>
```

For a small repository, a context or deployable-unit view is usually enough.
Do not mix classes, source modules, deployable services, and external systems in
one diagram.

## 2. Add repository guidance

Copy this block into the root `AGENTS.md` and replace the placeholders:

```md
## Architecture diagrams

- The source of truth for the <view name> is `<diagram-path>.md`.
- Keep it at the <chosen abstraction> level and derive relationships from
  `<evidence paths>`.
- Include <required actors or external systems>. Exclude <out-of-scope detail>.
- Label inferred, manual, unfinished, or unverified relationships explicitly.
- Use Mermaid `flowchart TD` for overviews and `sequenceDiagram` for request or
  event flows. Keep stable domain-based node IDs and short edge labels.
- Add `%% source[node-id]: path` comments beside nodes whose evidence is not
  obvious.
- Update the diagram only when a change alters a depicted boundary or
  relationship.
- Validate changes with `<validation command>` before finishing.
- Preserve existing layout and styling during refreshes unless the architecture
  itself requires a structural change.
```

Keep repository-wide rules at the Git root. Put a nested `AGENTS.md` near a
service only when its diagrams need more specific conventions.

## 3. Create the first diagram

Save this as Markdown so GitHub and other Mermaid-aware documentation tools can
render it without committing generated images:

````md
# <System or workflow> overview

This is a static source view. It does not prove deployed runtime behavior.

```mermaid
flowchart TD
    %% source[user]: <path or contract that establishes this actor>
    user["<Primary actor>"]

    %% source[system]: <entry point or deployment manifest>
    system["<System>"]

    %% source[dependency]: <configuration or client definition>
    dependency["<External dependency>"]

    user -->|<interaction>| system
    system -->|<protocol or data flow>| dependency
```

## Scope and evidence

| Element     | Source   | Confidence or limitation         |
| ----------- | -------- | -------------------------------- |
| `<element>` | `<path>` | `<direct, inferred, unverified>` |
````

Generate the initial version with a bounded prompt:

```text
Analyze <evidence paths>. Create <diagram-path>.md with one Mermaid
<diagram type> at the <abstraction> level for <audience>. Include <required
actors and dependencies>; exclude <out-of-scope detail>. Every relationship
must be supported by a tracked source path. Add source comments, an evidence
table, and explicit uncertainty labels. Do not change code or configuration.
```

## 4. Validate and review

If this template is being used from the dotfiles repository, copy
`_scripts/validate-mermaid.sh` into the target repository and pass the diagram
path to it. The script fails with installation guidance when Mermaid CLI is not
available and never downloads a transient renderer. In the dotfiles repository,
restore the tracked global Bun tools with `_scripts/bun-global-install.sh`.
Mermaid CLI also needs Chrome or Chromium; the validator reuses common local
browser installations and honors an explicit `PUPPETEER_EXECUTABLE_PATH`.

Review beyond syntax:

1. Every node and edge has a source or is labeled as inference.
2. The diagram stays at its declared abstraction level.
3. Manual and runtime-unverified paths are visible.
4. Names match source manifests and deployment configuration.
5. The text remains readable in a normal pull-request view.

## 5. Refresh without redrawing

```text
Compare <diagram-path>.md with changes under <evidence paths>. Update only
boundaries and relationships that changed. Preserve stable node IDs, diagram
direction, styling, source comments, and the evidence table. Report any
relationship the repository cannot prove. Validate Mermaid syntax afterward.
```

For non-interactive maintenance, the same prompt can be passed to
`codex exec --sandbox workspace-write`. Keep that as a local or read-only
review step first. Before adding write-capable CI, use the current official
Codex action and separate model access from untrusted repository code.

## References

- [Codex custom instructions with AGENTS.md](https://learn.chatgpt.com/docs/agent-configuration/agents-md)
- [Codex non-interactive mode](https://learn.chatgpt.com/docs/non-interactive-mode)
- [Mermaid flowchart syntax](https://mermaid.js.org/syntax/flowchart.html)
- [Mermaid CLI](https://github.com/mermaid-js/mermaid-cli)
- [C4 model abstractions](https://c4model.com/abstractions)
