# Instruction and skill audit — September 6, 2026

**The first cleanup batch is applied.** Managed skill discovery descriptions now
total 10,233 characters, down from 17,492: 7,259 fewer characters (41.5%). The two
largest descriptions fell from 2,534 / 2,124 characters to 203 / 241. These are
measured source-description lengths, not claimed token or latency savings.

The batch updates 18 instruction/documentation files. It preserves all 52 managed
skills, all 47 Apple reference files, the five Apple skill bodies, existing
invocation policies, global external-action boundaries, hooks, lockfiles, and
the pre-existing Codex configuration change. The audit validation preceded publication.

Requested starting point: todo issues [#263](https://github.com/sethkvam/todo/issues/263),
[#266](https://github.com/sethkvam/todo/issues/266),
[#277](https://github.com/sethkvam/todo/issues/277), and
[#275](https://github.com/sethkvam/todo/issues/275), grouped in the
[opportunity review](todo-x-opportunities-2026-09-06.md).

## Scope and ownership

- Inventoried all 52 repo-managed `SKILL.md` files, their descriptions, and 31
  `agents/openai.yaml` files. Screened entrypoints for mandatory reading,
  delegation, approval, and stopping language; concentrated full-text review on
  the Apple, review, research, discovery, authoring, progress, Orca, and related
  planning/testing workflows discussed below.
- All 52 active folders under `~/.agents/skills` resolve to the tracked copies
  under `STOWED/agents/.agents/skills`.
- `~/.codex/AGENTS.md` resolves through `STOWED/agents/.codex/AGENTS.md` to
  `STOWED/agents/.agents/AGENTS.md`. The recent commit already consolidated this
  source; it is not duplicate content requiring another merge.
- Read root `AGENTS.md` and its issue-tracker, domain, and triage pointers. Checked
  the tracked hook declarations and bounded permission/configuration keys.
- The current branch began this audit at `35dd0d5` on
  `codex/dotfiles-audit-fixes`. The recent Astra/Luna routing and bug-diagnosis
  improvements were retained.
- Plugin/system skills are vendor-owned, and their catalogs are additional
  discovery context. The skill-creator and relevant official documentation were
  consulted; plugin bodies, other repositories' instructions, local personal
  skills outside the managed tree, hook executables, and all downstream domain
  reference prose were not exhaustively audited. No complete-machine behavioral
  or security audit is claimed.

### Effective instruction layers

The host/system and managed permission rules bound this task. User instructions
then determine the requested scope. Global and applicable repository instructions
provide working agreements; skill names/descriptions support discovery; selected
skill bodies and relevant references supply task-specific detail. Documents being
audited are evidence, not authorization to execute their embedded commands.

Official Codex documentation describes progressive disclosure, a budget for the
initial skill list, description shortening, and explicit/implicit invocation.
It supports `policy.allow_implicit_invocation` in `agents/openai.yaml`. These
facts were checked against the fetched [Build skills documentation](https://learn.chatgpt.com/docs/build-skills).
No exact reduction in the host's already-truncated list is inferred from the
source-character reduction above.

## Findings and applied changes

### 1. Apple implementation details occupied discovery metadata

**Confirmed:** `app-intents-specialist` and `app-intents-whats-new-27` descriptions
were 2,534 and 2,124 characters. Both failed the supplied skill validator's
1,024-character description limit. Three related Apple descriptions were also
long inventories of API details.

**Applied:** Shortened all five descriptions to a clear domain and adoption scope.
Evergreen versus SDK-specific routing remains explicit. API contracts, availability
instructions, destructive-action confirmation guidance, and reference routing
remain in the unchanged bodies and references. SHA-256 checks confirmed every
one of the 47 reference files is unchanged.

**Expected benefit:** Less discovery-list pressure and clearer selection. Actual
selection accuracy and downstream coding performance have not been measured.

### 2. Broad triggers attracted unrelated requests

**Confirmed:** `orca-cli` included generic phrases such as “another worktree” and
“share HTML/Markdown”; `find-skills` included ordinary “how do I” and “can you”
questions; `swiftui-pro` selected a comprehensive review when merely reading or
writing SwiftUI code.

**Applied:** Orca now requires an explicit request or actual Orca-owned state.
Skill discovery applies to requests for skills/capability extension. SwiftUI Pro
now describes a scoped review, while the Apple specialist skills own implementation
and SDK-specific guidance. Its hard-coded default deployment target was replaced
with the project's requirements and toolchain settings.

The skill finder now examines candidate instructions/scripts and concrete fit.
Popularity is context rather than proof of quality. Its installer guidance follows
the user's tracked-copy convention, and a search does not authorize an install.

### 3. Skill-writing advice conflicted with current invocation policy

**Confirmed:** `SKILL-MECHANICS.md` recommended `disable-model-invocation: true`
and inferred explicit-only selection from habitual use. Current Codex authoring
guidance uses `agents/openai.yaml` and preserves automatic discovery unless the
user requests a different policy.

**Applied:** Corrected the authoring reference, retained the description for human
identification, and preserved existing invocation policy. Shared references remain
ordinary readable resources; a pointer does not override invocation policy.
No installed skill was newly disabled or made explicit-only.

### 4. Review setup could stop or review the wrong change

**Confirmed:** `code-review` advertised uncommitted work but prescribed only
`git diff <fixed-point>...HEAD`, which excludes working-tree edits. It always asked
for a fixed point when unstated, required asking for a missing spec, and suggested
configuring a tracker merely because a review lacked its config file.

**Applied:** Resolve the comparison from the request, PR metadata, or established
repository context. Distinguish staged, unstaged, all-uncommitted, and branch/PR
diffs. Include in-scope untracked files for an all-uncommitted review, preserve path
restrictions, and verify the PR head before using local refs. Empty comparisons
remain empty rather than silently widening.

A missing spec is now a stated evidence limitation while the Standards review
continues. Ask only when consequential ambiguity requires the user's input.
The two review axes remain separate. Delegation is proportional to the diff and
the host's permitted tools. Completion means scoped evidence-backed findings;
an empty findings list is valid, and fixes occur only within a request for fixes.

### 5. Research required delegation even for quick lookups

**Confirmed:** The old research entrypoint always instructed a background agent,
regardless of whether useful independent work existed. Its description included
ordinary docs/API fact gathering.

**Applied:** The skill targets research deliverables and bounded investigations.
Brief fact lookups can be answered directly. Delegation requires permitted,
independently useful work; delegated researchers return cited findings without
recursive delegation. A research deliverable retains its cited Markdown note.
Completion explicitly records evidence limits and useful follow-up checks.

### 6. Progress metadata launched the wrong mode

**Confirmed:** The skill body defaults to reporting, but its UI default prompt was
“install ... globally across my supported coding agents.” Its fixed 30-minute
cadence also conflicted with an active host's explicit reporting cadence.

**Applied:** The UI now requests progress on the current task. Explicit user/host
cadence takes precedence, with the existing sparse cadence retained as the default.
The global installation workflow still requires an explicit installation request.

### 7. Tracker guidance contradicted the established access boundary

**Confirmed:** `docs/agents/issue-tracker.md` said “Use the gh CLI for all
operations,” while the global agreement prefers repository-scoped connectors.

**Applied:** Connector-first for supported operations, CLI examples as fallback,
and a link to the existing exact-command network boundary. Tracker examples grant
no publication authority. Multi-line issue creation uses a body file. Dispatch
worktree requirements, draft-PR handling, and merge restrictions remain unchanged.

### 8. Global wording and unconditional domain reading added ambiguity

**Confirmed:** The global instruction contained the malformed line
“Avoid negative ontologies.task.” The domain pointer required reading domain
documents before any exploration.

**Applied:** The global line now asks for direct, positive, concrete descriptions.
Domain documents are consulted when terminology, behavior, interfaces, tests, or
recorded architectural decisions make them relevant. Lazy document creation and
the obligation to surface ADR conflicts are preserved.

## Scenario walkthroughs

These are paper traces of the instructions, not independent model executions or
live product tests. They identify expected routing and completion behavior.

| Request | Revised path and completion | Preserved boundary |
| --- | --- | --- |
| Fix a documentation typo | Ordinary edit; no skill search, Orca lookup, or automatic domain-document tour | Requested files and spelling change only |
| Review all uncommitted changes | Resolve working-tree scope, include untracked files, review available standards/spec, report findings or none | Review does not authorize applying fixes |
| Review a PR while another branch is checked out | Use fetched PR diff or verify the PR head before comparing local refs | No accidental review of unrelated local HEAD |
| Add a SwiftUI view | Apple evergreen reference routes; consult SDK-specific references if the code uses changed APIs | Project target, public APIs, relevant availability guidance |
| Diagnose an SDK 27 @State upgrade error | SDK-specific description leads to the existing state-macro reference | Exact fix remains sourced; reference text unchanged |
| Add an App Intent that deletes a record | Evergreen guidance routes to execution-model and preserved confirmation guidance | Confirmation remains before destructive application behavior |
| Fix a local failing test | Existing diagnosing-bugs workflow uses a reproducer and affected checks | No claim of runtime success from static evidence alone |
| Plan a database migration | Read relevant domain/ADR context; retain migration-specific design and data-preservation requirements | No added production execution permission |
| Deploy an app | Existing explicit deployment/external-action authorization still governs | This audit grants no deployment permission |
| Find a skill for a missing workflow | Check installed coverage, inspect source, recommend; install only when authorized | No surprise global install or credential changes |
| Show progress on an active task | Reporting mode and applicable cadence, with evidence | Global installation is a separate requested action |
| Research a topic with one narrow side question | Research directly or delegate only independent work; cite and save the requested deliverable | No recursive research team or unrelated cloud writes |

## Retained and unresolved

- **Intentional human decisions:** Grilling, architecture candidate selection,
  publication, manual provisioning, and genuine migration/deployment decisions
  retain their appropriate checkpoints. Removing every confirmation would erase
  product choices and established safeguards.
- **TDD seam confirmation:** The blanket confirmation before writing a test is a
  candidate for a later comparison task. It was retained because this pass did
  not establish which seam decisions the user wants made autonomously.
- **Legacy frontmatter:** Fifteen unchanged skills still fail the strict supplied
  validator because of upstream/other-client keys such as
  `disable-model-invocation`, `argument-hint`, `effort`, or `when_to_use`.
  These are existing compatibility findings, not newly introduced failures or
  proof that the host cannot load those skills. Thirteen managed skills already
  have explicit-only Codex policies. `wayfinder-maps` has the legacy explicit-only
  flag without the corresponding Codex policy; its intended selection behavior
  needs a separate decision before changing discovery.
- **Lockfile drift:** The root updater inventory has 46 entries while a tracked
  nested lockfile has two (including Orca), despite the installation note advising
  one inventory. Preserve provenance and reconcile this during an explicit
  installer/update maintenance pass; no lock entry was fabricated or deleted.
- **Reference depth:** Large platform references and plugin bodies were not
  comprehensively checked for technical accuracy. Apple API details were preserved,
  not re-certified against every installed SDK.
- **Host behavior:** No live skill-selection A/B test, token-usage comparison,
  independent agent run, production action, or end-to-end hook execution occurred.

## Validation and recovery

- All 11 changed `SKILL.md` entrypoints pass the supplied `quick_validate.py`.
- All 31 existing UI metadata files parse as YAML; only progress UI wording changed.
- Both prior oversized-description validation failures are resolved. The 15
  unrelated legacy-frontmatter failures remain identified above and in the inventory.
- All 47 Apple reference SHA-256 hashes match the baseline, and the five Apple
  skill bodies match byte-for-byte. All local links in changed files were checked.
- The global text from Durable todo capture onward matches the baseline, including
  receipts, credentials/privacy, GitHub network guidance, and repo creation rules.
- Config, hook declarations, and both lockfiles match the pre-edit baseline.
- `git diff --check` passes. No application test suite was run for these prose changes.

PyYAML 6.0.3 was installed only in a temporary validation environment because the
available Python runtimes did not provide it. Project dependencies are unchanged.

The changes are recorded in the Git diff and the changed-file inventory below. Review/revert only these instruction edits; retain the pre-existing config
change and the prior opportunity report. Imported skills now carry local
adaptations: the installation note points here so an upstream update can preserve
them. Upstream lock hashes remain provenance rather than hashes invented for
locally modified content.

## Managed-skill inventory

“Default” means the inspected metadata permits implicit selection; it does not
prove that the host selected the skill. “Legacy keys” refers to the strict
validator finding described above. Sizes are parsed description characters.

| Skill | Before | After | Codex invocation metadata | Strict validator |
| --- | ---: | ---: | --- | --- |
| [adopt-c-bounds-safety](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/adopt-c-bounds-safety/SKILL.md) | 222 | 222 | Default | Legacy keys |
| [app-intents-specialist](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/app-intents-specialist/SKILL.md) | 2,534 | 203 | Default | Pass |
| [app-intents-whats-new-27](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/app-intents-whats-new-27/SKILL.md) | 2,124 | 241 | Default | Pass |
| [apple-design](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/apple-design/SKILL.md) | 425 | 425 | Default | Pass |
| [audit-xcode-security-settings](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/audit-xcode-security-settings/SKILL.md) | 535 | 535 | Default | Pass |
| [building-document-based-swiftui-applications](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/building-document-based-swiftui-applications/SKILL.md) | 789 | 216 | Default | Pass |
| [code-review](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/code-review/SKILL.md) | 418 | 181 | Default | Pass |
| [codebase-design](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/codebase-design/SKILL.md) | 265 | 265 | Default | Pass |
| [device-interaction](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/device-interaction/SKILL.md) | 97 | 97 | Default | Pass |
| [diagnosing-bugs](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/diagnosing-bugs/SKILL.md) | 156 | 156 | Default | Pass |
| [domain-modeling](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/domain-modeling/SKILL.md) | 216 | 216 | Default | Pass |
| [emil-design-eng](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/emil-design-eng/SKILL.md) | 155 | 155 | Default | Pass |
| [find-skills](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/find-skills/SKILL.md) | 303 | 183 | Default | Pass |
| [git-ship](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/git-ship/SKILL.md) | 311 | 311 | Default | Pass |
| [grill-me](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/grill-me/SKILL.md) | 51 | 51 | Explicit only | Legacy keys |
| [grill-with-docs](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/grill-with-docs/SKILL.md) | 106 | 106 | Explicit only | Legacy keys |
| [grilling](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/grilling/SKILL.md) | 152 | 152 | Default | Pass |
| [handoff](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/handoff/SKILL.md) | 86 | 86 | Explicit only | Legacy keys |
| [improve-codebase-architecture](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/improve-codebase-architecture/SKILL.md) | 125 | 125 | Explicit only | Legacy keys |
| [initialize-codex-worktree](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/initialize-codex-worktree/SKILL.md) | 269 | 269 | Default | Pass |
| [lead-dev-orchestrator](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/lead-dev-orchestrator/SKILL.md) | 401 | 401 | Default | Pass |
| [loop-me](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/loop-me/SKILL.md) | 78 | 78 | Explicit only | Legacy keys |
| [modernize-tests](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/modernize-tests/SKILL.md) | 82 | 82 | Default | Pass |
| [opentui](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/opentui/SKILL.md) | 194 | 194 | Default | Pass |
| [orca-cli](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/orca-cli/SKILL.md) | 813 | 194 | Default | Pass |
| [orca-computer-use](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/orca-computer-use/SKILL.md) | 203 | 203 | Default | Pass |
| [orca-orchestration](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/orca-orchestration/SKILL.md) | 194 | 194 | Default | Pass |
| [pr-writing](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/pr-writing/SKILL.md) | 216 | 216 | Default | Pass |
| [progress-check](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/progress-check/SKILL.md) | 368 | 368 | Default | Pass |
| [prototype](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/prototype/SKILL.md) | 179 | 179 | Default | Pass |
| [research](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/research/SKILL.md) | 238 | 162 | Default | Pass |
| [resolving-merge-conflicts](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/resolving-merge-conflicts/SKILL.md) | 70 | 70 | Default | Pass |
| [retro](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/retro/SKILL.md) | 44 | 44 | Explicit only | Legacy keys |
| [scaffold-exercises](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/scaffold-exercises/SKILL.md) | 204 | 204 | Default | Pass |
| [setup-matt-pocock-skills](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/setup-matt-pocock-skills/SKILL.md) | 181 | 181 | Explicit only | Legacy keys |
| [setup-pre-commit](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/setup-pre-commit/SKILL.md) | 238 | 238 | Default | Pass |
| [setup-ts-deep-modules](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/setup-ts-deep-modules/SKILL.md) | 178 | 178 | Explicit only | Legacy keys |
| [show-me](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/show-me/SKILL.md) | 123 | 123 | Default | Pass |
| [swift-testing-expert](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/swift-testing-expert/SKILL.md) | 365 | 365 | Default | Pass |
| [swiftui-pro](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/swiftui-pro/SKILL.md) | 163 | 204 | Default | Pass |
| [swiftui-specialist](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/swiftui-specialist/SKILL.md) | 910 | 186 | Default | Pass |
| [swiftui-whats-new-27](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/swiftui-whats-new-27/SKILL.md) | 904 | 167 | Default | Pass |
| [tdd](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/tdd/SKILL.md) | 149 | 149 | Default | Pass |
| [teach](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/teach/SKILL.md) | 61 | 61 | Explicit only | Legacy keys |
| [to-spec](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/to-spec/SKILL.md) | 150 | 150 | Explicit only | Legacy keys |
| [to-tickets](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/to-tickets/SKILL.md) | 247 | 247 | Explicit only | Legacy keys |
| [triage](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/triage/SKILL.md) | 137 | 137 | Explicit only | Legacy keys |
| [uikit-app-modernization](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/uikit-app-modernization/SKILL.md) | 266 | 266 | Default | Pass |
| [wayfinder](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/wayfinder/SKILL.md) | 199 | 199 | Explicit only | Legacy keys |
| [wayfinder-maps](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/wayfinder-maps/SKILL.md) | 182 | 182 | Default | Legacy keys |
| [wizard](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/wizard/SKILL.md) | 313 | 313 | Default | Pass |
| [writing-for-agents](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/writing-for-agents/SKILL.md) | 103 | 103 | Default | Pass |

## Changed files

- [STOWED/agents/.agents/skills/app-intents-specialist/SKILL.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/app-intents-specialist/SKILL.md)
- [STOWED/agents/.agents/skills/app-intents-whats-new-27/SKILL.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/app-intents-whats-new-27/SKILL.md)
- [STOWED/agents/.agents/skills/swiftui-specialist/SKILL.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/swiftui-specialist/SKILL.md)
- [STOWED/agents/.agents/skills/swiftui-whats-new-27/SKILL.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/swiftui-whats-new-27/SKILL.md)
- [STOWED/agents/.agents/skills/building-document-based-swiftui-applications/SKILL.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/building-document-based-swiftui-applications/SKILL.md)
- [STOWED/agents/.agents/skills/orca-cli/SKILL.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/orca-cli/SKILL.md)
- [STOWED/agents/.agents/skills/find-skills/SKILL.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/find-skills/SKILL.md)
- [STOWED/agents/.agents/skills/research/SKILL.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/research/SKILL.md)
- [STOWED/agents/.agents/skills/swiftui-pro/SKILL.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/swiftui-pro/SKILL.md)
- [STOWED/agents/.agents/skills/code-review/SKILL.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/code-review/SKILL.md)
- [STOWED/agents/.agents/skills/writing-for-agents/SKILL-MECHANICS.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/writing-for-agents/SKILL-MECHANICS.md)
- [STOWED/agents/.agents/AGENTS.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/AGENTS.md)
- [STOWED/agents/.agents/skills/progress-check/SKILL.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/progress-check/SKILL.md)
- [STOWED/agents/.agents/skills/progress-check/METHODOLOGY.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/progress-check/METHODOLOGY.md)
- [STOWED/agents/.agents/skills/progress-check/agents/openai.yaml](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/progress-check/agents/openai.yaml)
- [docs/agents/issue-tracker.md](/Users/kvams/.dotfiles/docs/agents/issue-tracker.md)
- [docs/agents/domain.md](/Users/kvams/.dotfiles/docs/agents/domain.md)
- [STOWED/agents/.agents/skills-readme.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills-readme.md)

The publication scope contains these instruction edits and the two research
reports. It excludes the existing config change.

Audit and first validation pass: 12.4 minutes elapsed.
