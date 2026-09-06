---
name: code-review
description: "Review a branch, PR, selected diff, or uncommitted changes against repository standards and the available specification. Report supported findings with an explicit comparison scope."
---

Review the requested change along two separate axes:

- **Standards** — does the code conform to this repo's documented coding standards?
- **Spec** — does the code faithfully implement the originating issue / spec?

For a substantive diff, separate read-only reviewers can evaluate the axes when
delegation is permitted and independently useful. For a small review or when
delegation is unavailable, evaluate them directly and keep the findings separate.

Use the repository's existing issue-tracker guidance when available. Missing
tracker configuration is not a reason to configure the repository during a review.

## Process

### 1. Resolve the comparison scope

Use the user's specified PR, branch, commit, selected diff, or working-tree scope.
Infer a PR's base from its metadata and a branch's base from established repository
context. Ask only if materially different comparisons remain plausible.

Record the resolved base, paths, and diff command before reviewing:

- Branch/PR changes: compare the base's merge-base with `HEAD`, normally
  `git diff <base>...HEAD`, and record relevant commits.
- Staged changes: `git diff --cached`.
- Unstaged changes: `git diff`.
- All uncommitted changes: `git diff HEAD`, plus the in-scope untracked files
  identified by `git status --short` and inspected directly.

Keep any requested path restriction. Validate named refs before using them. If
the selected comparison is empty, report that result; do not silently widen it.
For a PR, use its fetched diff or verify that the local checkout matches its head
before comparing local refs.

### 2. Identify the spec source

Look for the originating spec, in this order:

1. Issue references in the commit messages (`#123`, `Closes #45`, GitLab `!67`, etc.) — fetch via the workflow in `docs/agents/issue-tracker.md`.
2. A path the user passed as an argument.
3. A spec file under `docs/`, `specs/`, or `.scratch/` matching the branch name or feature.
4. Use relevant requirements already supplied in the conversation. If no spec is
   available, state that limitation and continue the Standards review. Ask only
   when a missing requirement prevents judging a consequential behavior.

### 3. Identify the standards sources

Anything in the repo that documents how code should be written, such as `CODING_STANDARDS.md` or `CONTRIBUTING.md`.

On top of whatever the repo documents, the Standards axis always carries the **smell baseline** below — a fixed set of Fowler code smells (_Refactoring_, ch.3) that applies even when a repo documents nothing. Two rules bind it:

- **The repo overrides.** A documented repo standard always wins; where it endorses something the baseline would flag, suppress the smell.
- **Always a judgement call.** Each smell is a labelled heuristic ("possible Feature Envy"), never a hard violation — and, like any standard here, skip anything tooling already enforces.

Each smell reads *what it is* → *how to fix*; match it against the diff:

- **Mysterious Name** — a function, variable, or type whose name doesn't reveal what it does or holds. → rename it; if no honest name comes, the design's murky.
- **Duplicated Code** — the same logic shape appears in more than one hunk or file in the change. → extract the shared shape, call it from both.
- **Feature Envy** — a method that reaches into another object's data more than its own. → move the method onto the data it envies.
- **Data Clumps** — the same few fields or params keep travelling together (a type wanting to be born). → bundle them into one type, pass that.
- **Primitive Obsession** — a primitive or string standing in for a domain concept that deserves its own type. → give the concept its own small type.
- **Repeated Switches** — the same `switch`/`if`-cascade on the same type recurs across the change. → replace with polymorphism, or one map both sites share.
- **Shotgun Surgery** — one logical change forces scattered edits across many files in the diff. → gather what changes together into one module.
- **Divergent Change** — one file or module is edited for several unrelated reasons. → split so each module changes for one reason.
- **Speculative Generality** — abstraction, parameters, or hooks added for needs the spec doesn't have. → delete it; inline back until a real need shows.
- **Message Chains** — long `a.b().c().d()` navigation the caller shouldn't depend on. → hide the walk behind one method on the first object.
- **Middle Man** — a class or function that mostly just delegates onward. → cut it, call the real target direct.
- **Refused Bequest** — a subclass or implementer that ignores or overrides most of what it inherits. → drop the inheritance, use composition.

### 4. Evaluate both axes

Use the briefs below for direct review or for bounded read-only subagents through
the host's available delegation tools. Give each reviewer the resolved comparison
scope and source material; reviewers return findings without editing or delegating.

**Standards sub-agent prompt** — include:

- The full diff command and commit list.
- The list of standards-source files you found in step 3, **plus the smell baseline from step 3** pasted in full — the sub-agent has no other access to it.
- The brief: "Report — per file/hunk where relevant — (a) every place the diff violates a documented standard: cite the standard (file + the rule); and (b) any baseline smell you spot: name it and quote the hunk. Distinguish hard violations from judgement calls — documented-standard breaches can be hard, but baseline smells are always judgement calls, and a documented repo standard overrides the baseline. Skip anything tooling enforces. Under 400 words."

**Spec sub-agent prompt** — include:

- The diff command and commit list.
- The path or fetched contents of the spec.
- The brief: "Report: (a) requirements the spec asked for that are missing or partial; (b) behaviour in the diff that wasn't asked for (scope creep); (c) requirements that look implemented but where the implementation looks wrong. Quote the spec line for each finding. Under 400 words."

If the spec is missing, skip the Spec sub-agent and note this in the final report.

### 5. Aggregate

Present the two reports under `## Standards` and `## Spec` headings, verbatim or lightly cleaned. Do **not** merge or rerank findings — the two axes are deliberately separate (see _Why two axes_).

End with a one-line summary: total findings per axis, and the worst issue _within each axis_ (if any). Don't pick a single winner across axes — that's the reranking the separation exists to prevent.

## Completion

Finish when the in-scope changed files and relevant nearby code have been evaluated
against the available standards and requirements, and each reported finding has
supporting evidence. Separate defects from optional simplifications. State which
checks were run and which behaviors remain unverified; an empty findings list is
a valid result. Apply fixes only when included in the user's request, then verify
those fixes without expanding into unrelated cleanup.

## Why two axes

A change can pass one axis and fail the other:

- Code that follows every standard but implements the wrong thing → **Standards pass, Spec fail.**
- Code that does exactly what the issue asked but breaks the project's conventions → **Spec pass, Standards fail.**

Reporting them separately stops one axis from masking the other.
