# Domain Docs

This repository uses a single-context domain-documentation layout.

## Before exploring, read these

- `CONTEXT.md` at the repository root.
- Relevant ADRs under `docs/adr/`.

If these paths do not exist, proceed silently. Do not suggest creating them
upfront. The domain-modeling workflows create them lazily when terminology or
architectural decisions are actually resolved.

## File structure

```text
/
├── CONTEXT.md
├── docs/
│   └── adr/
└── ...
```

## Use the glossary’s vocabulary

When output names a domain concept—in an issue title, refactoring proposal,
hypothesis, or test name—use the term defined in `CONTEXT.md`. Do not drift to
synonyms the glossary explicitly avoids.

If a required concept is absent, reconsider whether the project actually uses
it or note the gap for domain modeling.

## Flag ADR conflicts

If proposed work contradicts an existing ADR, surface the conflict explicitly
instead of silently overriding it:

> Contradicts ADR-0007—but may be worth reopening because…
