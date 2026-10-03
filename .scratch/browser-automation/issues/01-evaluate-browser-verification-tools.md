# 01: Evaluate browser verification tools and the T3 fallback workflow

Category: enhancement
Status: needs-triage
State: open
Owner: sethkvam/dotfiles
Created: 2026-10-03
Blocked by: None recorded; confirm during triage.

**What to do:** Evaluate the browser tools used by coding agents, establish a
clear T3-first fallback workflow, and decide whether Chrome DevTools for agents
or another tool provides enough practical benefit to add to the dotfiles setup.
Preserve the existing Playwright CLI fallback while gathering evidence.

## Context and requested follow-up

This issue captures the analysis from the 2026-10-03 T3 Code conversation on
branch `t3code/browser-automation-alternatives`. The discussion began with:

> “The T3 browser reports no automation host, so I’m using the Playwright skill
> for browser verification.”

The user asked whether a different, better, or emerging technology should be
preferred, then requested a detailed repository to-do for later follow-up.
This is an evaluation backlog item; tool installation and configuration changes
remain future work.

## Evidence checked during the conversation

- The host's installed `~/.codex/skills/playwright/SKILL.md` describes a
  CLI-first workflow using `playwright-cli`; its wrapper invokes
  `npx --package @playwright/cli playwright-cli`. The installed skill already
  uses Microsoft's agent-oriented CLI. This host path is a discovery clue,
  not proof of repository ownership or a pinned installed package version.
- Microsoft's current Playwright CLI documentation recommends CLI plus skills
  for coding agents, citing lower context overhead than its MCP interface.
  This is upstream guidance, not a locally measured performance result.
- T3 `preview_status` returned `available: false`. A subsequent
  `preview_open({open: false})` created a tab identifier but still returned
  `available: false`. The second call requested background initialization.
  These results establish that automation was unavailable in that session;
  they do not establish the cause of the missing automation host.
- Official documentation for Playwright CLI, Playwright Test, agent-browser,
  Chrome DevTools for agents, and WebMCP was consulted. No comparative browser
  benchmark, alternative-tool installation, or T3 connection repair was
  performed.

Treat this as a dated snapshot. Recheck official documentation, installed
versions, and T3 capabilities when picking up the issue.

## Provisional recommendation

Prefer T3's collaborative browser for interactive verification inside T3, with
Playwright CLI as the general fallback when the native browser is unavailable.
Chrome DevTools for agents is the first complementary tool worth evaluating
for deeper diagnosis. Evaluate agent-browser against real workflows before
replacing the fallback. Watch WebMCP for applications we control.

| Tool | Useful role | Decision to investigate |
| --- | --- | --- |
| T3 collaborative browser | Shared browser verification that the user can follow inside T3. | Establish a reliable initialization sequence and investigate the unavailable automation host. |
| Playwright CLI plus skill | General interaction, element inspection, screenshots, and traces; the existing fallback. | Keep as the baseline and measure actual friction before replacing it. |
| Chrome DevTools for agents | Performance traces and insights, network inspection, and console errors with source-mapped stacks; exposes MCP and CLI interfaces. | Determine whether deeper diagnosis saves enough time to justify another tool. Official support covers Chrome and Chrome for Testing. |
| Vercel agent-browser | Agent-oriented CLI with compact accessibility snapshots, element references, sessions, recording, and a native Rust implementation using Chrome's debugging protocol. | Compare context use, reliability, observability, and maintenance against Playwright CLI; feature claims alone do not establish a local win. |
| WebMCP | Experimental page-defined structured actions such as `filter_results`, with explicit input schemas. Chrome documentation describes an origin trial and a local development flag. | Track maturity and consider a small experiment in an application we control if it solves a concrete need. |
| Playwright Test | Repeatable regression coverage with assertions, isolation, and Chromium, Firefox, and WebKit execution. | Retain as the option for durable tests of important flows when the regression risk warrants them. |

### Verification boundaries

- The T3 host connection and the choice of fallback are separate decisions.
  Switching automation tools does not establish why T3 could not attach.
- Agent-driven exploration supplies evidence about the exercised flow. Durable
  regression tests add explicit assertions and repeatable execution.
- A successful WebMCP action still leaves visible controls, keyboard operation,
  and layout to be verified through browser interaction. Consider WebMCP a
  complement to that work.
- Record the browser and execution environment with results. Desktop viewport
  emulation does not establish behavior on a physical mobile device.

## Follow-up plan

### 1. Establish the T3 baseline

Use `preview_status`, then attempt `preview_open` when no automation-capable
preview is attached. Inspect actionable errors and retry with corrected
arguments before switching tools. Record the T3 version, available tool
schemas, initialization arguments, and exact result. Determine whether the
failure reflects an unsupported environment, missing attachment, or another
host problem; preserve uncertainty until there is evidence.

Follow the active T3 runtime instructions for fallback eligibility. The mere
absence of an already-open preview should trigger initialization first.

### 2. Inventory versions, ownership, and compatibility

Identify the installed Playwright CLI version, skill and wrapper ownership,
browser versions, and relevant host configuration. Consult version-compatible
official documentation for each candidate. Inspect tracked manifests and
installer boundaries before proposing persistent changes. Avoid an upgrade
solely to match an upstream `latest` example.

For Chrome DevTools, compare CLI and MCP integration against the actual agent
runtime. Its documentation describes usage statistics enabled by default and
optional CrUX requests containing trace URLs. Evaluate the documented
`--no-usage-statistics` and `--no-performance-crux` options for a local setup,
and verify their availability in the selected version.

### 3. Run a bounded comparison on a local fixture

Start with Playwright CLI and Chrome DevTools on the same small application.
Include navigation, form input, a modal or DOM update that can stale element
references, a screenshot, and diagnosis of an intentional console or network
failure. Include a performance trace when evaluating a performance question.
Use fresh comparable state and synthetic data.

Record setup effort, elapsed time, retries or stale references, quality of
diagnostic evidence, and how easily the user can observe or take over. Measure
context consumption when available; label estimates and upstream claims.
Add agent-browser to the comparison if its capabilities address observed
friction. Broaden testing only when an unresolved question warrants it.

### 4. Decide the default and document exceptions

Record which tool serves each job: collaborative verification, general
fallback, deep diagnosis, and repeatable regression testing. Prefer the
smallest toolset that meets those needs. Keeping the existing fallback is a
valid outcome if alternatives do not demonstrate a useful improvement.

If adoption is justified, identify concrete tracked files, installation and
update ownership, supported versions, validation steps, and rollback before
implementation. Update the architecture overview only if a later change alters
a package boundary, provisioning path, managed target, or validation path.

### 5. Revisit WebMCP separately

Check its current browser support and API maturity. If experimenting is useful,
choose one explicit application action and verify both its structured result
and resulting UI state. Keep this optional; a WebMCP prototype is not required
to settle the browser fallback decision.

## Acceptance criteria

- [ ] Record current T3, agent runtime, browser, and baseline CLI versions, plus
  the relevant installation/configuration owners.
- [ ] Reproduce the T3 status/open sequence and document either working native
  automation or the precise remaining limitation and supported fallback.
- [ ] Compare Playwright CLI with Chrome DevTools on the bounded fixture;
  preserve timings, diagnostic evidence, and material limitations.
- [ ] Record whether agent-browser warrants a trial; include comparison results
  if trialed, or the reason for deferring it.
- [ ] Record WebMCP's current status and a concrete adopt, experiment, or defer
  decision; a prototype is optional.
- [ ] Document the recommended tool selection and distinguish exploratory
  evidence, automated regression coverage, and physical-device validation.
- [ ] Record the conclusion in this issue. If a standing workflow is adopted,
  place it in `../spec.md`; capture any remaining implementation as a separate
  scoped issue. Close this evaluation with its resolution, retaining the
  canonical triage role.

## Sources and related work

Official sources consulted on 2026-10-03:

- [Microsoft Playwright CLI](https://github.com/microsoft/playwright-cli):
  CLI-versus-MCP guidance, sessions, snapshots, traces, and live monitoring.
- [Chrome DevTools for agents](https://github.com/ChromeDevTools/chrome-devtools-mcp):
  MCP/CLI interfaces, supported browser scope, diagnostics, and data options.
- [agent-browser documentation](https://agent-browser.dev/) and
  [Vercel project](https://github.com/vercel-labs/agent-browser): current
  architecture, compact snapshots, and agent workflows.
- [WebMCP documentation](https://developer.chrome.com/docs/ai/webmcp/):
  page-defined tools, experimental availability, APIs, and limitations.
- [Playwright Test](https://playwright.dev/docs/intro): assertions, isolation,
  browser support, and repeatable execution.
- [Local tracker conventions](../../../docs/agents/issue-tracker.md).
- Related but separate environment:
  [Hetzner provisioning readiness](../../hetzner-vps/issues/01-fix-provisioning-readiness.md)
  already includes a VPS Playwright CLI/headless-browser proof task. Reuse
  relevant learnings while recording Mac/T3 and VPS evidence separately.

## Comments

- 2026-10-03: Captured at the user's request for later follow-up. The current
  recommendation is provisional; alternative tools have not been benchmarked
  in this thread.
