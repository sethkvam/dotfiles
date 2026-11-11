# OpenRouter and Herdr fit analysis

Checked against primary sources and the local dotfiles checkout on 2026-08-11.
This is a decision record, not an implementation plan. Statements are marked as
**confirmed**, **inference**, or **unknown** so product claims are not confused
with conclusions about this particular workflow.

## Executive answer

- **Herdr: likely useful, but only for the CLI-heavy part of the workflow.**
  **Inference.** It directly addresses a demonstrated pattern here: Codex and
  OpenCode, tmux, multiple worktrees, remote-agent plans, and the need to see
  which long-running agent needs attention. The incremental value is semantic
  agent state, native Codex/OpenCode session restore, remote attach, and an
  agent-control API. Its value is low when work stays in Codex Desktop or only
  one terminal agent runs at a time.
- **OpenRouter: conditionally useful as a separate multi-model/API lane, not as
  the default replacement for the existing ChatGPT-credit workflow.**
  **Inference.** It would add broad model choice, provider/model fallback,
  consolidated exact cost accounting for OpenRouter-billed API usage, BYOK,
  and policy-based routing.
  However, the current workflow already pays for and locally estimates a
  ChatGPT Business/Enterprise-style Codex allowance. OpenRouter usage is a
  separate prepaid API bill, adds another processor between source code and the
  model provider, and would not belong in the existing 1,000-credit allowance
  estimate.
- **They are complementary, not substitutes.** **Confirmed.** OpenRouter is an
  inference gateway. Herdr is a local terminal runtime/multiplexer and does not
  choose or bill models. A Codex or OpenCode process running inside Herdr could
  use OpenRouter, a direct provider, or a ChatGPT-backed login independently.

## Which “Herdr” this analyzes

**Confirmed.** This analysis uses [herdr.dev](https://herdr.dev/) and the
[official `herdrdev/herdr` repository](https://github.com/herdrdev/herdr): the
local, agent-aware terminal runtime that explicitly supports Codex and
OpenCode. That is the product that matches this repository.

There is also a separate [Herdr.org](https://herdr.org/) landing page for a
hosted-looking workflow control plane with agent routing, shared memory, human
gates, and fleet observability. **Unknown.** Its public page has no API,
pricing, privacy, terms, technical documentation, or product-access detail
beyond “request access,” so there is not enough primary-source evidence to
evaluate it responsibly.

## Local evidence and current baseline

The following are **confirmed** from this checkout or read-only local commands
on 2026-08-11:

- [`homebrew/Brewfile`](../../homebrew/Brewfile) already declares `herdr`,
  `tmux`, `opencode`, and Codex; the current host has Herdr 0.8.0, tmux 3.7b,
  OpenCode 1.18.15, and Codex CLI 0.147.0 on `PATH`.
- Herdr's default session existed as configuration but was not running when
  checked, and `herdr integration status` reported every built-in integration,
  including Codex and OpenCode, as not installed. These are transient host
  observations, not evidence that Herdr is never used.
- [`STOWED/tmux/.tmux.conf`](../../STOWED/tmux/.tmux.conf) already supplies panes,
  activity alerts, a large scrollback, and the `ai-credits` status display.
- [`STOWED/agents/.config/opencode/opencode.json`](../../STOWED/agents/.config/opencode/opencode.json)
  sets permissions but does not pin a provider. No tracked OpenRouter
  configuration was present.
- `STOWED/agents/.codex/config.toml` (tracked then; host-owned since ADR 0003)
  currently defaults to the OpenAI/Codex model `gpt-5.6-sol`, includes Codex
  Desktop settings, and does not declare an OpenRouter model provider.
- The live `~/.codex/config.toml` and `~/.codex/hooks.json` are symlinks to the
  tracked files above. Herdr documents that its Codex integration writes a hook,
  updates `hooks.json`, and changes `config.toml`; installing it on this host
  would therefore mutate tracked safety configuration, not isolated generated
  state. [Herdr Codex integration behavior](https://herdr.dev/docs/integrations/).
- [`_docs/ai-credit-tracker.md`](../ai-credit-tracker.md) and
  [`docs/adr/0001-estimate-ai-credits-from-local-metadata.md`](../../docs/adr/0001-estimate-ai-credits-from-local-metadata.md)
  deliberately make the machine-local, metadata-only ledger primary. They also
  state that API-key usage follows API billing and must not be mixed into the
  ChatGPT allowance estimate.
- [`_docs/hetzner-vps-agent-coding-plan.md`](../hetzner-vps-agent-coding-plan.md)
  documents a headless, SSH-reachable Codex workflow. That is a strong match
  for Herdr's remote-persistent terminal model.

## Capability comparison

| Question | OpenRouter | Herdr |
| --- | --- | --- |
| Primary job | **Confirmed:** managed multi-model inference gateway and aggregator. | **Confirmed:** local background terminal server, multiplexer, agent state detector, and automation surface. |
| Model access | **Confirmed:** current pricing advertises 400+ models and 70+ providers on paid plans. | **Not applicable:** runs the agent CLI and leaves model/provider choice to that CLI. |
| Provider routing | **Confirmed:** default routing weights healthy providers toward lower price; callers can sort/filter by price, throughput, latency, provider, quantization, parameters, price ceiling, and data policy. | **Not applicable.** |
| Fallbacks | **Confirmed:** provider fallback is on by default; an ordered `models` list can also fall back across models for errors such as rate limits, downtime, moderation, or context validation. | **Confirmed:** process/session persistence and native agent resume, not inference fallback. |
| BYOK | **Confirmed:** encrypted upstream provider keys can be prioritized or reserved as fallback, with optional shared OpenRouter capacity after them. | **Not applicable:** the launched agent keeps using its own existing credentials. |
| Usage/cost visibility | **Confirmed:** response-level native token counts, cost, reasoning and cache details; Activity groups spend/tokens/requests and exports CSV/PDF. | **Confirmed:** pane and agent state, output, waits, events, logs, and session metadata. **Not provided:** model cost or authoritative token accounting. |
| API compatibility | **Confirmed:** OpenAI-compatible Chat Completions and a beta, stateless OpenAI-compatible Responses API. | **Not applicable:** local newline-delimited JSON socket plus CLI wrappers, not an OpenAI API. |
| Privacy boundary | Prompts pass through OpenRouter and then the selected provider. Default content logging is off, metadata is retained, and a small prompt sample can be anonymously categorized. Provider policy remains a second boundary. | Terminal processes, scrollback, and state stay on the host in normal use; optional saved pane history is off by default because it can contain secrets. Herdr does make documented network checks for agent-detection manifests unless disabled. |
| Price | Provider inference price plus OpenRouter fees; details below. | Apache-2.0 open-source binary with no published charge for the local product. Enterprise/partnership contact exists, but no public commercial price was found. |

Primary sources for this table:
[OpenRouter pricing](https://openrouter.ai/pricing),
[provider routing](https://openrouter.ai/docs/guides/routing/provider-selection),
[model fallback](https://openrouter.ai/docs/guides/routing/model-fallbacks),
[BYOK](https://openrouter.ai/docs/guides/overview/auth/byok),
[usage accounting](https://openrouter.ai/docs/cookbook/administration/usage-accounting),
[activity export](https://openrouter.ai/docs/cookbook/administration/activity-export),
[Responses API](https://openrouter.ai/docs/api/reference/responses/overview),
[Herdr repository and license](https://github.com/herdrdev/herdr),
[Herdr agents](https://herdr.dev/docs/agents/),
[Herdr socket API](https://herdr.dev/docs/socket-api/), and
[Herdr session state](https://herdr.dev/docs/session-state/).

## OpenRouter: where it could help

### Model breadth and reliability

**Confirmed.** A single OpenRouter key can reach the current paid catalog of
400+ models and 70+ providers. For one model served by several providers, the
default strategy deprioritizes providers with significant outages in the last
30 seconds, weights the stable low-cost candidates by inverse-square price,
and keeps the rest as fallbacks. Callers can override this with provider order,
allow/deny lists, parameter requirements, ZDR, price limits, latency, or
throughput preferences. [Pricing](https://openrouter.ai/pricing) and
[provider-routing documentation](https://openrouter.ai/docs/guides/routing/provider-selection).

**Confirmed.** Cross-model fallback is explicit rather than automatic magic:
the caller supplies models in priority order. The ultimately used model is
reported and determines price. [Model-fallback documentation](https://openrouter.ai/docs/guides/routing/model-fallbacks).

**Inference.** This is useful when comparing non-OpenAI coding models, when a
specific upstream provider's rate limit interrupts work, or when one
organization-wide key and spend view is more valuable than direct provider
accounts. It adds less value when the desired model is already reliably
available under the current ChatGPT Codex entitlement.

### Pricing and BYOK

**Confirmed.** Pay-as-you-go currently has no minimum ongoing spend. OpenRouter
passes through model prices without an inference markup and charges a 5.5%
platform fee when credits are purchased; official current material states a
$0.80 minimum purchase fee. The free plan advertises 25+ free models and 50
requests/day. [Pricing](https://openrouter.ai/pricing) and
[official fee explanation](https://openrouter.ai/blog/tutorials/any-coding-agent/).

**Confirmed.** Current canonical pricing measures the BYOK fee-free allowance
by equivalent list-price inference, not request count: pay-as-you-go includes
$25,000/month and Enterprise $200,000/month without a BYOK fee; usage above the
allowance is charged 5%. BYOK keys are encrypted, can be filtered by model,
OpenRouter key, or member, and can be configured to prevent fallback to shared
OpenRouter capacity. [Pricing](https://openrouter.ai/pricing) and
[BYOK behavior](https://openrouter.ai/docs/guides/overview/auth/byok).

**Confirmed.** The service is prepaid. Purchases range from $5 to $25,000 per
transaction, refunds for unused credits are limited to 24 hours, platform fees
are non-refundable, and OpenRouter reserves the right to expire unused credits
after 365 days. [Terms, sections 4.1–4.2](https://openrouter.ai/terms).

**Inference.** OpenRouter is not a way to stretch the existing 1,000 ChatGPT
credits. It creates separate API spend. Its cost advantage here would have to
come from deliberately using cheaper models or avoiding multiple provider
subscriptions, not from converting the current allowance.

### Observability and the local ledger

**Confirmed.** Every OpenRouter response includes native-tokenizer prompt,
completion, reasoning, cached-token, and cost details. The hosted Activity view
tracks OpenRouter-credit spend plus estimated BYOK spend, tokens, and request
counts and can group by model, API key, or organization member. BYOK dollar
figures are estimates at market rates and may not reflect direct-provider
discounts. [Usage accounting](https://openrouter.ai/docs/cookbook/administration/usage-accounting)
and [activity export](https://openrouter.ai/docs/cookbook/administration/activity-export).

**Inference.** That hosted accounting would be more authoritative for
OpenRouter-billed requests than reconstructing their cost from OpenCode's local
database. It does not replace the existing local ledger's privacy and
cross-surface goals, and it would introduce a second accounting domain. The
current OpenCode adapter explicitly ignores provider IDs other than `openai`
and `openai-codex`, so OpenRouter events would not enter that estimate at all.
OpenRouter would therefore need to remain a separate spend view to avoid
presenting API dollars as ChatGPT credits. This is a design consequence, not
an implementation recommendation.

### Privacy, retention, and training

**Confirmed.** OpenRouter says it does not store prompt/response content by
default and does not use inputs or outputs for model training. It does retain
request metadata such as token counts and latency. It samples a small number of
prompts for anonymous categorization; without the content-use opt-in, the
category is not associated with an account, and the categorizer uses a
zero-retention model. [Data-collection documentation](https://openrouter.ai/docs/guides/privacy/data-collection)
and [privacy policy](https://openrouter.ai/privacy/).

**Confirmed.** Two separate content opt-ins exist. Private input/output logging
stores prompts and responses for at least three months and possibly longer
until deletion is requested. A separate consent lets OpenRouter use content to
improve the product for a 1% usage discount. The Terms grant materially broader
rights when prompt/chat logging is enabled, including anonymized commercial
use. [Input/output logging](https://openrouter.ai/docs/guides/features/input-output-logging)
and [Terms, sections 6.2–6.5](https://openrouter.ai/terms).

**Confirmed.** Upstream providers have separate retention/training terms.
Account, guardrail, and per-request policy can exclude training providers or
enforce zero-data-retention endpoints. ZDR applies to inference-provider
routing, not optional tools/plugins, and can remove first-party endpoints—for
example, OpenAI ZDR excludes first-party OpenAI while Azure can remain.
[Provider logging](https://openrouter.ai/docs/guides/privacy/provider-logging/)
and [ZDR](https://openrouter.ai/docs/guides/features/zdr).

**Inference.** With content logging and content-use disabled plus ZDR enforced,
OpenRouter can fit the user's metadata-only preference reasonably well, but it
is still a wider trust boundary than a direct provider: source code transits
OpenRouter and an upstream endpoint, and policy correctness depends on
OpenRouter's endpoint metadata and contracts. For employer code, provider
approval and the applicable model terms matter more than the default toggle
state.

### Codex and OpenCode fit

**Confirmed.** OpenCode supports OpenRouter as a built-in provider. Its
terminal and desktop apps share the same configuration and credentials; model
selection and upstream provider preferences can be set per model.
[OpenRouter's OpenCode integration](https://openrouter.ai/docs/cookbook/coding-agents/opencode-integration)
and [OpenCode provider documentation](https://opencode.ai/docs/providers).

**Confirmed.** Codex CLI supports custom OpenAI-compatible providers, and
OpenRouter publishes a Codex CLI integration. Current OpenRouter guidance says
Codex custom providers must use the Responses wire API. OpenRouter's Responses
API is still labeled beta and stateless.
[Codex tutorial](https://openrouter.ai/blog/tutorials/codex-cli-openrouter/),
[Codex integration](https://openrouter.ai/docs/cookbook/coding-agents/codex-cli),
and [Responses API status](https://openrouter.ai/docs/api/reference/responses/overview).

**Confirmed operational caveat.** OpenRouter's two current Codex pages do not
show the same provider block: the tutorial says `wire_api = "responses"` is
mandatory, while the cookbook's displayed block omits it and uses a newer
command-based authentication pattern for model-catalog refresh. The stricter
union of those requirements is the safer interpretation, but the discrepancy
is documentation drift.

**Unknown.** The official integration is scoped to Codex CLI. One cookbook note
mentions that Codex Desktop must see the environment variable on Windows, but
there is no complete, explicit compatibility contract for the current macOS
Codex Desktop experience, plugins, or ChatGPT subscription features when a
custom OpenRouter provider is active. OpenRouter's clearest fit here is
therefore OpenCode and Codex CLI, not an assumed drop-in replacement for the
current Desktop workflow.

### OpenRouter operational and vendor risks

- **Confirmed:** it adds a gateway dependency as well as the upstream model
  provider. The status page reported all listed systems operational, 100%
  90-day uptime, and no incident in the prior 14 days when checked, but the
  Terms make models available only “as available.”
  [Current status](https://status.openrouter.ai/) and
  [Terms, section 5.4](https://openrouter.ai/terms).
- **Confirmed:** OpenRouter can add/remove models, model providers can change
  their terms or restrict access, and OpenRouter disclaims responsibility for
  provider data handling and availability. [Terms, sections 1, 5, and 17](https://openrouter.ai/terms).
- **Confirmed:** model/provider fallback can change the serving endpoint and,
  with cross-model fallback, behavior and price. Pinning order, parameters,
  data policy, and price limits is required when reproducibility matters.
  [Provider routing](https://openrouter.ai/docs/guides/routing/provider-selection)
  and [model fallback](https://openrouter.ai/docs/guides/routing/model-fallbacks).
- **Inference:** multi-provider normalization can expose subtle differences in
  tool calling, structured output, caching, tokenization, moderation, and error
  behavior. OpenRouter filters for declared capability but cannot make every
  provider semantically identical.
- **Unknown:** whether the user's employer permits an aggregator to process
  proprietary repositories, which OpenRouter/provider contract terms apply to
  that work, and whether the current direct entitlement is cheaper at actual
  monthly usage.

## Herdr: where it could help

### Incremental value over the existing tmux setup

**Confirmed.** Herdr keeps real PTYs in a background server, lets the client
detach and reattach locally or over SSH, detects Codex and OpenCode, rolls
`blocked`, `working`, `done`, and `idle` state up across panes/tabs/workspaces,
and provides local CLI/socket operations to read, prompt, wait on, start, and
attach to agents. [Overview](https://herdr.dev/),
[agent behavior](https://herdr.dev/docs/agents/), and
[socket API](https://herdr.dev/docs/socket-api/).

**Confirmed.** Official integrations support native session references for
Codex and lifecycle plus session reporting for OpenCode. After a Herdr server
restart, current integrations can resume Codex with `codex resume` and OpenCode
with `opencode --session`. A normal detach is stronger: the original process
never stops. [Integrations](https://herdr.dev/docs/integrations/) and
[session-state matrix](https://herdr.dev/docs/session-state/).

**Inference.** Tmux already provides panes, persistence, activity alerts, and
the local credit status. Herdr earns its place only if semantic status and
agent-aware control remove real pane-policing overhead. The strongest fit is
several simultaneous CLI agents or a long-lived SSH host; the weakest fit is
one Codex Desktop thread, where Herdr cannot own the app's terminal.

### Cost, credentials, and model behavior

**Confirmed.** Herdr 0.8.0 is an Apache-2.0 Rust project and the local binary is
already installed. The public project describes no fee for the local runtime;
its only business pricing signal is an enterprise/partnership email.
[Repository](https://github.com/herdrdev/herdr) and
[license](https://github.com/herdrdev/herdr/blob/master/LICENSE).

**Confirmed.** Herdr neither supplies models nor acts as a credential gateway.
It owns terminals and launches supported agent executables with arguments; the
agents retain their own model, subscription, API key, sandbox, and approval
behavior. [Agent automation](https://herdr.dev/docs/agent-automation/).

**Inference.** This makes Herdr compatible with the current ChatGPT allowance
and local ledger without changing their accounting semantics. It could also run
an OpenRouter-configured agent, but would not observe authoritative inference
cost unless another integration reports it.

### Local privacy and security boundary

**Confirmed.** Herdr's ordinary server, socket, session files, logs, and PTYs
are local. Optional pane screen-history persistence is off by default because
terminal output may contain secrets, tokens, prompts, and command output. When
enabled, history is stored beside the session snapshot and should be treated
like shell history. [Session-state documentation](https://herdr.dev/docs/session-state/)
and [configuration/log locations](https://herdr.dev/docs/configuration/).

**Confirmed.** “Local” does not mean “no network behavior.” Herdr automatically
checks herdr.dev for agent-detection manifest updates unless the check is
disabled. Its remote mode uses OpenSSH and can, after an interactive prompt,
install a matching Herdr binary on the remote host; it may also generate a
temporary SSH config with keepalives and a private control socket.
[Agent manifests](https://herdr.dev/docs/agents/) and
[remote behavior](https://herdr.dev/docs/persistence-remote/).

**Confirmed.** The local socket is a powerful control plane: it can read and
send terminal input, start agents, run pane commands, install integrations,
and stop the server. Plugins are local executable commands, and the public
marketplace is an automatic, unreviewed index of GitHub repositories.
[Socket capabilities](https://herdr.dev/docs/socket-api/) and
[marketplace trust model](https://herdr.dev/docs/marketplace/).

**Inference.** Herdr does not add another company to the model-data path, but
it does expand the local execution and persistence surface. The material risk
is not model training; it is local socket/plugin authority, stored terminal
content, automatic manifest updates, tracked configuration mutation by
integration installers, and accidental automation of the wrong pane or agent.

### Herdr operational risks

- **Confirmed:** screen-manifest detection can label an unusual new prompt
  `idle` instead of `blocked`. Herdr documents this as a visibility/wait issue,
  not authority to take a destructive action. [Blocked-state behavior](https://herdr.dev/docs/agents/).
- **Confirmed:** server restart restores layout but not arbitrary running
  processes; native agent resume depends on a current integration and valid
  session reference. Live server handoff is experimental.
  [Session-state matrix](https://herdr.dev/docs/session-state/).
- **Confirmed:** Herdr can run inside tmux, but it cannot inspect an inner tmux
  session launched inside a Herdr pane. That nesting direction hides the agent
  behind `tmux`. [Agent detection limitation](https://herdr.dev/docs/agents/).
- **Confirmed locally:** the Codex and OpenCode integrations are not installed.
  Enabling the Codex integration is not a read-only trial on this machine,
  because the documented writes to `hooks.json` and `config.toml` would land in
  Stow-managed tracked files. That conflicts with treating current hooks and
  hardening as review-controlled configuration.
- **Confirmed:** protocol compatibility is versioned, but clients are told to
  check the server version and tolerate unknown fields. Updates that require a
  server restart can terminate pane processes if live handoff is unavailable.
  [Socket protocol](https://herdr.dev/docs/socket-api/) and
  [update behavior](https://herdr.dev/docs/install/).
- **Unknown:** whether semantic state saves enough attention in the user's real
  daily workload to justify operating both tmux and Herdr, or migrating that
  workflow. Installation alone does not answer this; the default Herdr session
  was not active at the time of inspection.

## Decision matrix for this workflow

| If the recurring pain is… | Better match | Confidence | Why |
| --- | --- | --- | --- |
| Too many CLI agents/worktrees and not knowing which needs input | Herdr | High | This is its primary local agent-state and persistence function. |
| Long-running Codex/OpenCode work on an SSH host or from a phone | Herdr | High | Native remote attach and persistent server match the existing VPS direction. |
| Codex Desktop is the primary surface | Neither, for this pain | High | Herdr owns terminals; OpenRouter changes inference, not Desktop task management. |
| Trying Claude, Gemini, open models, or cheaper task-specific models in OpenCode | OpenRouter | High | OpenCode has a first-class OpenRouter provider and model picker. |
| Exact API spend by model/key/team | OpenRouter | High | Hosted response accounting and Activity data are authoritative for its own billed requests. |
| Preserving the existing 1,000-credit ChatGPT estimate | Current direct workflow | High | OpenRouter is separately billed and Herdr does not change usage accounting. |
| Reducing the number of parties that see employer source code | Current direct provider path or Herdr alone | High | OpenRouter adds a gateway plus a potentially variable upstream provider. |
| Provider outage/rate-limit fallback during CLI coding | OpenRouter | Medium-high | Fallback is strong, but compatibility and output behavior can vary by endpoint/model. |
| Keeping prompts/responses out of a new hosted observability store | Herdr plus current local ledger | High | Herdr is local; OpenRouter metadata is hosted even when content logging is off. |

## Overall judgment

**Inference.** The stronger near-term fit is **Herdr**, because it is already
installed, does not change the current model entitlement or privacy-preserving
ledger semantics, and maps to the user's terminal, worktree, and remote-agent
workflow. Its Codex integration is not a harmless toggle here: installing it
would mutate tracked hooks and safety configuration. The benefit is contingent
on regularly running at least two CLI agents or needing remote persistence;
otherwise tmux plus Codex Desktop already covers most of the practical surface.

**Inference.** **OpenRouter is worth considering only for a clearly separate
goal:** multi-model experimentation, cheaper non-default models, provider
fallback, or team API accounting—most naturally through OpenCode or Codex CLI.
It is not presently justified as the universal default for this repository's
work because it duplicates billing/observability, expands the source-code data
path, has beta Responses-API exposure in Codex, and would make the current
ChatGPT-credit display incomplete unless the two billing domains remain
explicitly distinct.

## Facts still needed for a final economic decision

These are **unknown** and cannot be derived from public product documentation:

1. The percentage of coding time spent in Codex Desktop versus Codex/OpenCode
   terminal sessions.
2. How often two or more terminal agents are active concurrently and how much
   time is lost checking panes or reconnecting to remote work.
3. Actual monthly token mix and model choice for work that could move to an API
   lane, compared with the effective cost of the existing ChatGPT allowance.
4. Employer approval for OpenRouter and for each upstream provider/model term,
   including proprietary source code, data residency, retention, and DPA needs.
5. Whether the desired OpenRouter models preserve the tool-calling and patch
   reliability expected from the current Codex model on representative tasks.
