# Recent saved X links: local implementation opportunities

Reviewed September 6, 2026. **Start with an instruction audit, one measured CLI improvement, and a bounded context-management experiment.** Adopt additional tools when an active workflow demonstrates a gap.

## Scope and evidence

A GitHub search of `sethkvam/todo` issues created since August 30 returned 66 issues, including 51 X links. Filtering the original message timestamps to September 3–6 in America/Los_Angeles gives **40 links**. September 3 at 00:00 PDT is an inclusive practical cutoff; the exact release instant was not established. [Official Astra release date](https://developers.openai.com/api/docs/changelog#september-2026).

This reviews issues already imported by `imessage-todo review`. It includes recently saved older posts, such as #259 from February. Eleven links saved before the cutoff are excluded.

X's official oEmbed endpoint returned text for 39/40 links in 1.71 seconds. The supplemental public FxTwitter mirror supplied full text, quoted context, and articles for the same 39 in 1.42 seconds. Original X links below remain the author sources. Mirror text was compared with the official previews where possible. #297 returned 404 in both paths. Videos and image-only demonstrations were not visually assessed.

“Local” means code, files, and interfaces on the Mac. Codex inference, public notices, GitHub access, and App Store operations still use hosted services. Tools were researched, not installed or benchmarked.

## Existing setup

Current inspection found 52 repo-managed skill entrypoints plus separate plugin skills. You already have grilling, show-me, teach, code-review, progress-check, SwiftUI, testing, and App Intents guidance. Two Apple-domain descriptions have first lines exceeding 2,000 characters. That is a concrete audit candidate, not evidence that the underlying guidance is unnecessary. [Managed skills](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills).

The on-disk configuration uses Astra/high with memories enabled, without the context-management opt-in, manual context thresholds, or default subagent model. CLI version: 0.153.4. This does not establish every desktop/session override or account eligibility. [Configuration](/Users/kvams/.dotfiles/STOWED/agents/.codex/config.toml).

Existing tools include the importer, a local GitHub workbench with fixtures and disposable SQLite state, and a usage-reset watcher. The workbench currently restricts its repository to dotfiles; it is not already a general todo dashboard. [Importer](/Users/kvams/.dotfiles/_docs/zzzz_Archive/imessage-todo/_docs/imessage-todo-ingestion.md), [workbench](/Users/kvams/.dotfiles/docs/agents/issue-workbench-web-sqlite.md), [watcher](/Users/kvams/.dotfiles/_docs/codex-limit-watch.md).

## Ranked opportunities

Effort estimates are rough hands-on estimates for the smallest useful experiment, not delivery commitments.

| Priority | Opportunity | Go/no-go and first scope | Effort | Success criterion |
| --- | --- | --- | --- | --- |
| 1 | Instruction audit: #263, #266, #277, #275, #276, #270 | **GO.** Inventory owned instructions; propose a small cleanup batch for overlapping triggers, conflicting rules, and unnecessary reading. Preserve domain knowledge and useful action boundaries. | 2–4h | Representative tasks need less irrelevant reading or intervention without weakened verification. |
| 2 | CLI cleanup: #274, #299, #262 | **GO.** Measure one importer/workbench path with representative fixtures; change only supported bottlenecks or unnecessary indirection. | 2–4h | Scenarios remain correct; speedup claims have before/after measurements. |
| 3 | Context management: #271, #270 | **GO pilot.** Confirm eligibility and try the documented opt-in in a separate new task. | 15–30m setup, then one long task | Earlier decisions remain recoverable after rollover without unacceptable usage or corrections. |
| 4 | Cross-agent search: #284 | **GO pilot.** Try cass over a small selected archive, lexical search first. | 1–2h | Find five known past decisions reliably and faster than existing lookup. |
| 5 | Mixed-model delegation: #252, #269, #268 | **GO adapted pilot.** One or two explicit Luna extraction workers; Astra owns judgment and integration. | 30–60m | Total task time/usage improves after counting coordination and rework. |
| 6 | Visual planning/learning: #300, #261, part of #267 | **GO reuse.** Combine existing show-me and grilling for one decision, or teach for one practical lesson. | 30–60m | Reach a decision or retain a skill with less back-and-forth. |
| 7 | API emulation: #294 | **GO when needed.** Test one integration contract that existing fixtures cannot cover. | 2–4h | Expose a meaningful retry/auth/pagination/failure case without real-provider writes. |
| 8 | Concept art to game scene: #279, optional #283/#259 | **GO creative spike.** One scene and asset set, screenshots, measured frame time. | Half to one day | Scene meets the intended art direction and works in the actual engine on the Mac. |
| 9 | Apple release tooling: #254, #256, #257 | **GO near release.** Reuse Apple skills; try one local ASC build/screenshot workflow or dry run. | 1–3h once app is ready | Remove repeated manual work for that app. |
| 10 | Personal recall matcher: #295 | **CONDITIONAL GO.** Manually entered product list, official notices, possible matches with dates and source links. | 1–2 days for rough prototype | Known matches/nonmatches and feed failures are handled visibly. |

## Evidence and practical limits

**Instruction audit.** The source article favors narrower discovery descriptions, selective references, and clear completion boundaries. Your setup supplies concrete targets. Consolidate saved audit prompts into one job. [Provencher article](https://x.com/pvncher/status/2095991462416490862), [audit prompt](https://x.com/av1dlive/status/2096578191691518314), [official instruction guidance](https://developers.openai.com/api/docs/guides/latest-model#instruction-following).

**CLI cleanup.** The posts motivate a bounded review, but establish no defect or speedup in your code. A no-change finding is acceptable. [CLI example](https://x.com/viticci/status/2096133624181432439), [elegance review](https://x.com/jinjingliang/status/2095539062484398520).

**Context management.** Official docs support notes across windows and searching earlier messages/tool results within the same task. It is experimental and account-dependent: Models names Plus/Pro, while the config reference also names Pro Lite. Existing memories are a separate feature. Claimed token savings remain unverified. [Models](https://learn.chatgpt.com/docs/models#experimental-context-management), [configuration](https://learn.chatgpt.com/docs/config-file/config-reference).

**cass.** Upstream supports local search across agent histories and Apple Silicon installation. Start with selected sources; semantic models are optional downloads. The useful distinction from context management is cross-agent/cross-task retrieval. [Project](https://github.com/Dicklesworthstone/coding_agent_session_search).

**Mixed models.** Explicit model-specific subagents are supported, but more workers can increase total tokens. The linked package defaults to six concurrent agents, Astra/low and Luna/max, plus several role files. Copying it wholesale is a poor fit; test a narrow assignment first. [Official subagents](https://learn.chatgpt.com/docs/agent-configuration/subagents), [linked package](https://github.com/donvito/codex-astra-luna-orchestrator).

**Emulate.** Upstream supplies local stateful services, including GitHub and Linear. Current gh-backed paths would need an explicit test transport seam; installation alone will not redirect them. Emulator results do not establish real-provider compatibility. [Upstream](https://github.com/vercel-labs/emulate).

**Game art.** The author's workflow is a concrete experiment. A community Blender MCP implementation exists, but the post does not identify which implementation was used. Review the selected integration and measure the engine output; neither quality nor 60 fps was reproduced here. [Author](https://x.com/anshuc/status/2096008086901113339), [community implementation](https://github.com/ahujasid/blender-mcp).

**Apple tools.** ASC has local build/screenshot and workflow dry-run commands alongside remote distribution actions. Adopt for a real app approaching release; much of the recommended SwiftUI/testing skill coverage already exists. [ASC](https://github.com/rorkai/App-Store-Connect-CLI).

**Recall matcher.** This is the clearest new household utility in the set. A complete automatic shopping-cart alert service hides difficult retailer access and lot matching. FDA's enforcement API updates weekly and explicitly cautions against public-alert or recall-lifecycle uses. A private supplemental matcher should cite official public and retailer/manufacturer notices, expose freshness, and never treat silence as proof of safety. [Idea](https://x.com/taylorlorenz/status/2095637411858694443), [FDA API limits](https://open.fda.gov/apis/food/enforcement/), [FDA notices](https://www.fda.gov/safety/recalls-market-withdrawals-safety-alerts).

## No-go choices worth emphasizing

- **Blank global AGENTS and fixed context settings (#253):** Low reasoning is valid per task; this bundle is not a validated optimization. Keep useful agreements and automatic thresholds until evidence calls for tuning. [Post](https://x.com/exm7777/status/2096599803300123077), [configuration reference](https://learn.chatgpt.com/docs/config-file/config-reference).
- **Custom usage HUD (#273):** Codenotch already exists and the repo already has a watcher. Trial the app if persistent visibility is missing; avoid maintaining another backend. Its adapters depend on providers' internal interfaces. [Codenotch](https://github.com/vinzdg/codenotch).
- **Full council/annotation/repeat loop (#267):** Retain one visual decision and one challenge for consequential work; avoid open-ended coordination. [Post](https://x.com/mark_a_phelps/status/2096319560974479428).
- **Hermes migration and broad skill packs (#265/#301/#296):** No demonstrated capability gap justifies another agent system or blanket installs. [Hermes](https://github.com/NousResearch/hermes-agent).
- **Cloudflare migration, e-ink hardware, cinema, structural simulation (#281/#282/#293/#280):** Revisit for a specific product goal. They do not currently justify their scope for this local improvement pass.
- **Uninspected external skill checker (#264):** The linked service was not readable through the web reader. No basis to recommend installing it or trusting its safety/uninstall claims.

## Complete link ledger

GO reuse means use an existing capability. CONDITIONAL GO means a bounded experiment when the stated need exists. HOLD means insufficient evidence.

| Todo issue | Saved (Pacific) | Original post | Topic | Decision | Reason / next action |
| --- | --- | --- | --- | --- | --- |
| [#301](https://github.com/sethkvam/todo/issues/301) | 09-03, 07:49 | [chenchengpro](https://x.com/chenchengpro/status/2095461259949052264) | Six-skill roundup | **NO-GO bulk install** | Choose a missing workflow only when an active task needs it; existing presentation, implementation, and writing guidance already overlaps. |
| [#300](https://github.com/sethkvam/todo/issues/300) | 09-03, 14:37 | [dexhorthy](https://x.com/dexhorthy/status/2095589619660136592) | Visual planning plus questioning | **GO reuse** | Combine existing grilling and show-me for one concrete decision; no new orchestration framework. |
| [#299](https://github.com/sethkvam/todo/issues/299) | 09-03, 14:37 | [jinjingliang](https://x.com/jinjingliang/status/2095539062484398520) | Elegance review | **GO bounded** | Add a focused simplicity pass to an existing diff review; preserve behavior and measure any performance claim. |
| [#298](https://github.com/sethkvam/todo/issues/298) | 09-03, 14:57 | [davidkpiano](https://x.com/davidkpiano/status/2095332439459532930) | Animated Mermaid simulation | **NO-GO standalone build** | Use as an optional explanatory artifact when state transitions need it. Keep repository architecture diagrams at their established level. |
| [#297](https://github.com/sethkvam/todo/issues/297) | 09-03, 14:58 | [acyutaharidas](https://x.com/acyutaharidas/status/2095416590682767483) | Unavailable post | **HOLD** | X oEmbed and the supplemental mirror both returned 404; content cannot be assessed. |
| [#296](https://github.com/sethkvam/todo/issues/296) | 09-03, 15:44 | [jakubkrehel](https://x.com/jakubkrehel/status/2095536111804150211) | Reusable design skills | **NO-GO bulk install** | The post advocates personal skill reuse; adopt only a demonstrated gap, not popularity-driven additions. |
| [#295](https://github.com/sethkvam/todo/issues/295) | 09-03, 16:03 | [taylorlorenz](https://x.com/taylorlorenz/status/2095637411858694443) | Personal food-recall assistant | **CONDITIONAL GO** | Prototype a local shopping-list matcher against official notices; show possible matches and freshness. Do not promise comprehensive or immediate safety alerts. |
| [#294](https://github.com/sethkvam/todo/issues/294) | 09-03, 19:47 | [rhyssullivan](https://x.com/rhyssullivan/status/2095691201026621620) | Local API emulation | **GO targeted pilot** | Try upstream Emulate on one integration contract when current fakes are insufficient; emulator results still need live-provider confirmation. |
| [#293](https://github.com/sethkvam/todo/issues/293) | 09-03, 20:55 | [xkevintale](https://x.com/xkevintale/status/2095548624755212749) | Multiplayer 3D cinema | **NO-GO now** | Substantial realtime and content-service scope without a demonstrated personal need; keep as creative reference. |
| [#291](https://github.com/sethkvam/todo/issues/291) | 09-03, 20:59 | [backnotprop](https://x.com/backnotprop/status/2095684233217868023) | Multi-agent status skill | **GO reuse** | Use existing progress-check and native task status tools; no additional status system needed. |
| [#289](https://github.com/sethkvam/todo/issues/289) | 09-04, 07:44 | [bholmesdev](https://x.com/bholmesdev/status/2095871467359473974) | Accounts to follow | **NO-GO implementation** | Reading list, with no concrete local implementation proposed. |
| [#284](https://github.com/sethkvam/todo/issues/284) | 09-04, 08:29 | [doodlestein](https://x.com/doodlestein/status/2095881217576988676) | Cross-agent session search with cass | **GO pilot** | Index a small selected local archive and test retrieval of five known past decisions before adding more sources. |
| [#283](https://github.com/sethkvam/todo/issues/283) | 09-04, 08:59 | [bartekk349090](https://x.com/bartekk349090/status/2095660530543309098) | Godot sprite stacking | **CONDITIONAL GO** | A one-scene art experiment if it suits an active game; the video technique itself was not visually validated. |
| [#282](https://github.com/sethkvam/todo/issues/282) | 09-04, 09:05 | [raemondbw](https://x.com/raemondbw/status/2095705823096033427) | OpenTrailPaper bike computer | **NO-GO now** | An e-ink/GPS hardware project, beyond a local-machine software improvement; revisit if building bike hardware becomes the goal. |
| [#281](https://github.com/sethkvam/todo/issues/281) | 09-04, 09:34 | [mitchellkeller_](https://x.com/mitchellkeller_/status/2095576450791346626) | Cloudflare platform enthusiasm | **NO-GO migration** | Choose hosting when a specific app needs it; this provides no reason to migrate local tools or assume every capability is free. |
| [#280](https://github.com/sethkvam/todo/issues/280) | 09-04, 09:42 | [voxagonlabs](https://x.com/voxagonlabs/status/2095882330170687651) | Structural-integrity simulation demo | **NO-GO now** | Keep as game inspiration; no reviewed implementation or measured fit for your current projects. |
| [#279](https://github.com/sethkvam/todo/issues/279) | 09-04, 18:30 | [anshuc](https://x.com/anshuc/status/2096008086901113339) | Concept art to Blender/game scene | **GO bounded prototype** | One scene, one asset set, screenshots and measured frame time; avoid committing to a whole game or an assumed 60 fps. |
| [#277](https://github.com/sethkvam/todo/issues/277) | 09-04, 21:33 | [joedevon](https://x.com/joedevon/status/2095996826596024745) | Instruction audit | **GO first** | Same priority-one opportunity as #263 and #266; consolidate overlapping saved prompts into one audit. |
| [#276](https://github.com/sethkvam/todo/issues/276) | 09-05, 07:52 | [boringmarketer](https://x.com/boringmarketer/status/2096220825401622701) | Accountable engineering owner prompt | **GO narrow adaptation** | Use observable completion and a small scope; do not paste another 31-point policy over existing instructions. |
| [#275](https://github.com/sethkvam/todo/issues/275) | 09-05, 07:52 | [danialhasan](https://x.com/danialhasan/status/2095976500235297200) | Agent setup cleanup | **GO first** | Use as supporting motivation for the instruction audit, with proposed edits tied to concrete friction. |
| [#274](https://github.com/sethkvam/todo/issues/274) | 09-05, 08:51 | [viticci](https://x.com/viticci/status/2096133624181432439) | CLI cleanup and performance | **GO high priority** | Measure one imessage-todo or issue-workbench path with fixtures, identify bottlenecks, change only justified code, and compare. |
| [#273](https://github.com/sethkvam/todo/issues/273) | 09-05, 09:05 | [hivinz_](https://x.com/hivinz_/status/2096256684801060980) | Codenotch usage HUD | **NO-GO custom rebuild** | Trial the existing app only if persistent visibility is missing; avoid building a second usage backend beside codex-limit-watch. |
| [#271](https://github.com/sethkvam/todo/issues/271) | 09-05, 13:26 | [songkeys](https://x.com/songkeys/status/2096160937422315824) | Context-management opt-in | **GO experimental pilot** | Documented feature. Verify eligible account and new-task activation; measure continuity and usage instead of assuming savings. |
| [#270](https://github.com/sethkvam/todo/issues/270) | 09-05, 19:17 | [gengdaj](https://x.com/gengdaj/status/2096250847944737002) | Context, instruction, and effort tuning | **GO selectively** | Audit instructions and trial task-specific effort; speed and token-efficiency claims remain anecdotal. |
| [#269](https://github.com/sethkvam/todo/issues/269) | 09-06, 07:19 | [pvncher](https://x.com/pvncher/status/2096573786116050974) | Multi-agent orchestration article | **GO reference** | Use bounded roles and compact evidence packets; this is guidance for #252/#268, not another tool to install. |
| [#268](https://github.com/sethkvam/todo/issues/268) | 09-06, 07:19 | [pvncher](https://x.com/pvncher/status/2096574735534403618) | Sol worker with Astra advisor | **CONDITIONAL GO** | Try only where usage or latency is a measured concern; one narrow advisory checkpoint, no repeated review loop. |
| [#267](https://github.com/sethkvam/todo/issues/267) | 09-06, 07:21 | [mark_a_phelps](https://x.com/mark_a_phelps/status/2096319560974479428) | Grill, council, annotate, repeat | **NO-GO full process** | Keep visual feedback and one independent challenge for consequential decisions; the full loop duplicates existing planning skills. |
| [#266](https://github.com/sethkvam/todo/issues/266) | 09-06, 07:22 | [ziwenxu_](https://x.com/ziwenxu_/status/2096462096519365026) | Astra instruction-debt article | **GO first** | Same instruction-audit work as #277/#263, not a separate project. |
| [#265](https://github.com/sethkvam/todo/issues/265) | 09-06, 07:22 | [unfilialman](https://x.com/unfilialman/status/2096582937642701068) | Hermes agent | **NO-GO switch** | A different agent system adds migration and maintenance; the reply does not establish a missing capability worth switching for. |
| [#264](https://github.com/sethkvam/todo/issues/264) | 09-06, 07:22 | [aaryan7476](https://x.com/aaryan7476/status/2096564611856384341) | External skill checker | **NO-GO install pending evidence** | Linked service was not inspectable through the web reader. A checker would not establish safety or uninstall correctness; review specific files locally. |
| [#263](https://github.com/sethkvam/todo/issues/263) | 09-06, 08:18 | [av1dlive](https://x.com/av1dlive/status/2096578191691518314) | Instruction-debt audit prompt | **GO first** | Best concrete starting brief: inventory scope and conflicts, propose exact edits, and retain useful boundaries. The separate life-automation article is not adopted. |
| [#262](https://github.com/sethkvam/todo/issues/262) | 09-06, 08:24 | [vinhnx](https://x.com/vinhnx/status/2096567973012197733) | Review, fix, test prompt | **GO bounded** | Reuse existing code-review and keep severity and regression evidence; stop after the scoped findings are addressed. |
| [#261](https://github.com/sethkvam/todo/issues/261) | 09-06, 08:25 | [21dvy_t](https://x.com/21dvy_t/status/2096359856290890186) | Teaching plus local learning notes | **GO reuse** | Use existing teach skill and AI engineering learning plan for one practical lesson; add a vault only if it improves recall. |
| [#259](https://github.com/sethkvam/todo/issues/259) | 09-06, 08:43 | [xordev](https://x.com/xordev/status/2021356467115462961) | Shader-programming techniques | **CONDITIONAL GO** | Saved within the window although authored in February. Choose one effect for a game spike; media was not visually assessed. |
| [#257](https://github.com/sethkvam/todo/issues/257) | 09-06, 08:49 | [paulsolt](https://x.com/paulsolt/status/2096307290814947807) | iOS skills collection | **GO reuse** | You already have much of the suggested SwiftUI/testing/App Intents coverage; use it and fill concrete gaps when a build exposes them. |
| [#256](https://github.com/sethkvam/todo/issues/256) | 09-06, 08:49 | [paulsolt](https://x.com/paulsolt/status/2096568531890352413) | Apple-authored SwiftUI skills | **GO reuse** | Already present in the managed skill tree; validate with an actual app rather than reinstalling duplicate packs. |
| [#255](https://github.com/sethkvam/todo/issues/255) | 09-06, 08:50 | [sriniously](https://x.com/sriniously/status/2096470366382358765) | Audience-demand commentary | **NO-GO implementation** | Useful reminder to validate demand, but no local-machine project follows directly from this post. |
| [#254](https://github.com/sethkvam/todo/issues/254) | 09-06, 08:57 | [rudrank](https://x.com/rudrank/status/2096595527085555965) | App Store Connect CLI | **CONDITIONAL GO** | Adopt near an Apple app release for a local build/screenshot or dry-run workflow; App Store actions still use Apple's service. |
| [#253](https://github.com/sethkvam/todo/issues/253) | 09-06, 08:57 | [exm7777](https://x.com/exm7777/status/2096599803300123077) | Blank AGENTS and fixed context settings | **NO-GO bundle** | Low effort is valid per task, but fixed context/compaction overrides and deleting useful global instructions have no demonstrated benefit here. |
| [#252](https://github.com/sethkvam/todo/issues/252) | 09-06, 10:56 | [melvindvivas](https://x.com/melvindvivas/status/2096631909539606638) | Astra coordinator and Luna workers | **GO adapted pilot** | Try one or two narrow extraction workers under Astra; skip wholesale installation and global six-agent/Luna-max defaults. |

## Review boundaries

All 40 in-scope links have a disposition; 39 have retrieved text. The unavailable post and video-only details are not represented as verified. Primary project documentation supports capability claims. No installation, benchmark, security audit, tenant test, or playtest was performed. The existing dirty Codex config was untouched. No GitHub issue state, label, body, or comment changed.

Recommended next task: priority 1's small instruction audit, then priority 2's measured CLI pass. Run the context experiment separately so behavior changes remain attributable.
