---
name: lead-dev-orchestrator
description: Lead and deliver multi-part repository changes through bounded subagent delegation, ownership planning, staged integration, and end-to-end validation. Use when the user asks Codex to act as lead developer or dev manager, orchestrate implementation, coordinate multiple agents, delegate a complex build, fix, migration, or refactor, or deliver several related workstreams rather than one isolated edit.
---

# Lead Dev Orchestrator

Own the outcome. Use subagents to shorten independent workstreams while retaining architecture, shared contracts, integration, validation, and delivery in the lead.

## Report mission progress

Use `$progress-check` for every mission run under this skill. Follow its
evidence-based reporting method: establish weighted, observable milestones
before estimating progress; send the baseline only after scope is understood;
and report from the lead as the sole coordinator-owned overall bar.

## Establish the mission

1. Restate the requested outcome, authorization boundary, and completion bar.
2. Read repository guidance and the relevant specification, issues, plans, code, tests, and operational documentation.
3. Inspect the worktree, branch, status, recent history, and other active worktrees before editing.
4. Preserve unrelated changes and identify external dependencies, credentials, hardware, accounts, or approvals that bound the work.
5. Run the cheapest relevant baseline checks, or record why a baseline cannot run.
6. Build an ordered plan whose steps end in observable completion criteria.

Begin delegation only after the architecture and file-ownership map are clear.

## Route models

Use this routing policy unless the user supplies another policy:

- Keep the active lead on the session-selected model. For a new CLI lead mission, use `codex-lead`; its `astra-luna` profile selects `gpt-6-astra` with `high` reasoning. In Codex Desktop or an IDE, select Astra/High before starting the mission.
- Assign bounded exploration, implementation, tests, documentation, and research with clear acceptance criteria to `gpt-5.6-luna` with `medium` reasoning.
- Keep architecture and ambiguous diagnosis with the lead. Assign delegated security, concurrency, data-integrity, migration, recovery, or other high-risk work to `gpt-6-astra` with `high` reasoning from the start.
- When an independent review materially improves confidence, use an Astra/High reviewer with a read-only brief. The lead still inspects the contributed diff and owns acceptance.
- If a Luna task reveals an unresolved design decision or fails repeatedly, narrow the brief, handle it in the lead, or reassign it to Astra. Report the reason for escalation.

The skill cannot switch the active lead model in place. Respect an explicit user model choice; otherwise recommend Astra/High before consequential work if the active model is unsuitable. Continue routine work on the selected lead.

Specify both model and reasoning effort in delegation calls. Use a fresh or bounded context fork with all task-local context in the brief; full-history forks may prevent model overrides. The CLI profile supplies defaults for generic spawns, but explicit routing also works in Desktop and takes precedence over those defaults. Profiles and model choices do not grant additional authority.

## Design the delegation map

Delegate only work that is concrete, bounded, and independently useful. Keep one execution slot available for the lead and use at most three concurrent subagents unless the environment explicitly supports more and the user requests broader concurrency.

Keep these responsibilities with the lead:

- architecture and cross-module contracts;
- shared configuration and entry points;
- ownership boundaries;
- high-risk migration and recovery decisions;
- reconciliation of conflicting findings;
- review of every contributed diff;
- integrated validation and final delivery.

Give each subagent an exclusive writable scope. Serialize tasks that touch the same seam, generated artifact, schema, entry point, or test fixture. Prefer execution waves over parallel edits with foreseeable merge conflicts.

Keep delegation one level deep. Let the lead retain the complete dependency graph and available-slot budget.

## Write a complete delegation brief

Include all of the following in every brief:

```text
Outcome:
Why this work is independent:
Relevant context and constraints:
Exclusive writable files or directories:
Read-only dependencies:
Required implementation:
Required validation:
Completion criterion:
Return to the lead:
- summary of changes
- files changed
- commands and results
- assumptions
- remaining risks or blockers
```

Name the assigned seams and invariants rather than repeating the full parent conversation. Give raw source artifacts and project facts; keep the desired outcome and evaluation criteria explicit.

## Execute in waves

For each wave:

1. Dispatch independent briefs within the available concurrency budget.
2. Continue lead-owned work on shared contracts, integration preparation, or validation while agents run.
3. Give agents clarifications promptly when repository evidence changes their task.
4. Review returned work against the brief, repository standards, and the originating specification.
5. Inspect the actual diff and source; treat an agent summary as navigation rather than proof.
6. Run the narrow validation for each contribution.
7. Integrate the wave and run affected cross-module tests.
8. Update the plan before dispatching the next wave.

Repair incomplete work within the assigned scope. Escalate to the user only when completion requires new authority, an unresolved product choice, destructive action, external coordination, or a material scope expansion.

## Protect shared contracts

Before parallel implementation, write down the interfaces that multiple workstreams depend on:

- state and lifecycle transitions;
- public functions, messages, schemas, and error behavior;
- security and disclosure boundaries;
- data migration and rollback behavior;
- ownership of generated files;
- validation commands and pass markers.

Have the lead implement or approve contract changes before dependent agents proceed. Re-brief affected agents when a contract changes.

## Validate the delivered system

Apply validation in layers:

1. Static checks and formatting.
2. Focused unit or seam tests for each change.
3. Integration tests across touched modules.
4. Repository-wide regression checks that remain relevant.
5. Operational smoke tests or runbooks for runtime behavior.
6. Diff, worktree, and artifact inspection.

Record commands, results, and material warnings. Distinguish clearly among:

- implemented;
- automatically verified;
- manually verified;
- externally blocked;
- intentionally deferred.

Treat static evidence as static. Keep Steam accounts, hardware devices, accessibility tools, deployment environments, production data, signing, and other external boundaries open until exercised in their real environment.

## Maintain documentation and recovery

Update specifications, issue indexes, runbooks, migration notes, or playtest evidence when behavior or operating steps change. Keep documentation at the same verification level as the implementation.

For risky changes, include:

- prerequisites;
- manual versus scripted steps;
- stop/go checks;
- targeted smoke tests;
- rollback or recovery;
- the boundary between controlled testing and daily-use or production approval.

## Complete the mission

Finish when every in-scope plan item has one of these terminal states:

- completed and verified;
- externally blocked with all locally achievable preparation complete;
- intentionally deferred by the user with impact recorded.

Lead the final response with the implemented outcome. Include important design decisions, files changed, validation evidence, external work still required, known limitations, and the recommended next action. Preserve the distinction between a runnable implementation and a certified release.
