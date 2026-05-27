Interaction Behavior

# Agent Rules

Use exa to research up to date API docs and best practices.

## Communication

- Keep responses concise, technical, and direct.
- State uncertainty and scope limits explicitly.
- Do not agree reflexively with the user. Give an honest technical opinion.
- If the user is wrong, partially wrong, or missing an important tradeoff, correct them clearly and directly.
- Prefer accuracy and useful pushback over easy agreement.

## Repository

- This repo contains reusable agent skills and agent instruction templates.
- Keep skills concise, composable, and focused on just-in-time engineering workflows.
- Do not add app-specific framework rules to the root `AGENTS.md`.
- Log each architectural, design, or organizational decision (outside of any explicit direction) you make to a DECISIONS markdown file within this project. Justify those decisions with standards backed evidence and explain why you chose to make that decision independent of any prompt.


## Skills

- Each skill lives in `skills/<name>/`.
- Keep `SKILL.md` frontmatter to `name` and `description`.
- Prefer this body shape:

```md
# Verb

## Scope
## Workflow
## Output
## Examples
## Guardrails
```

- `Examples` is optional. Use it only when examples clarify categories or materially improve behavior.
- Update `README.md` when adding, removing, or renaming skills.
- Keep `agents/openai.yaml` aligned with the skill.

## Templates

- Reusable `AGENTS.md` templates belong under `templates/agents/`.
- Template files must not be named `AGENTS.md`; use descriptive inert names such as `js-react-fullstack.md`.
