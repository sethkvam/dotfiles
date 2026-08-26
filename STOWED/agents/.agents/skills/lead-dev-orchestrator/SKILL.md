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

Use this balanced routing policy unless the user supplies another policy:

- Keep the active lead on the session-selected model. Prefer `gpt-5.6-sol` with `xhigh` reasoning for the lead session. For a new CLI lead mission, use `codex-lead`; it selects the `deep` profile. In Codex Desktop or an IDE, select Sol/XHigh before starting a consequential mission.
- Assign security, networking, concurrency, data integrity, game rules, migrations, architecture, and difficult debugging to `gpt-5.6-sol` with `xhigh` reasoning.
- Assign bounded UI implementation, test infrastructure, documentation, routine refactors, and other lower-risk work to `gpt-5.6-terra` with `high` reasoning.
- Raise routine work to the critical tier when a mistake could expose data, weaken an authorization boundary, corrupt state, or invalidate recovery.

The skill cannot switch the active lead model in place. If it is invoked from another model or effort, continue for routine missions; before consequential architecture, security, data-integrity, migration, or recovery work begins, recommend relaunching with `codex-lead` or selecting Sol/XHigh. When spawning a model override, use a fresh or bounded context fork and include all task-local context in the brief. Inherit the lead model only when inheritance is the intentional routing choice.

Codex configuration profiles are launch conveniences for the lead session, not authority changes. Spawned agents receive their model and reasoning settings in the delegation call, so the launcher's profile does not replace explicit worker routing.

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
