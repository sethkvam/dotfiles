# Swift skills review — 2026-09-06

Installed two skills from [Paul Solt's article](https://x.com/PaulSolt/status/2042716870512353294): SwiftUI Pro and Swift Testing Expert. No evidence of malicious instructions, credential collection, exfiltration, executable hooks, or hidden downloads was found in the installed payloads. This is a static source review, not a guarantee of safety or technical correctness, and does not cover future upstream updates.

## Installed selections

| Skill | Source commit | Reason |
| --- | --- | --- |
| `swiftui-pro` | [twostraws/SwiftUI-Agent-Skill](https://github.com/twostraws/SwiftUI-Agent-Skill/tree/be297ff80dddec529af1f9b1f1f114aab6c9d11c), `be297ff80dddec529af1f9b1f1f114aab6c9d11c` | Compact SwiftUI review guidance covering accessibility, state, navigation, and performance; no executable scripts. |
| `swift-testing-expert` | [AvdLee/Swift-Testing-Agent-Skill](https://github.com/AvdLee/Swift-Testing-Agent-Skill/tree/798e9b1a2bcac164d4f0c781908199e754f0bab6), `798e9b1a2bcac164d4f0c781908199e754f0bab6` | Focused testing guidance, deterministic async tests, isolation, and incremental XCTest migration; documentation only. |

Read every installed Markdown file and SwiftUI's metadata/SVG; checked the PNG structure and file inventory. The selected payloads contain 24 files total and no executable scripts or symlinks. Code examples remain examples; none were executed. External links are references and recommendations, not automatic network actions.

SwiftUI Pro has opinionated defaults: Swift 6.2+, iOS 26 for new apps, one type per file, and broad modern-API/concurrency preferences. These are not evidence of the user's preferences and must yield to the actual project/toolchain constraints. Swift Testing examples also require toolchain validation when applied. This review does not certify every API claim.

## Other candidates and findings

The remaining repositories received an inventory/entry-point review and targeted inspection of security-sensitive operations, not exhaustive approval of every file. They were not installed.

- **Paul Hudson's Swift Concurrency Pro** (`bee3f69ba17142da148d3c5406f148ed62592b69`): a concrete correctness problem in `references/testing.md` says suite-level `.serialized` affects only parameterized tests. [Apple's documentation](https://developer.apple.com/documentation/testing/parallelizationtrait) says it serializes contained test functions and sub-suites too. Withheld rather than install conflicting guidance alongside the testing skill.
- **Paul Hudson's Swift Testing Pro** (`2d6bba14a3c8bf3694f218b92fffe617c41ae43e`): overlaps the selected testing skill; did not install both.
- **SwiftData Pro** (`922d989473a9914210b41529a1ac5636aff4b8c1`): asserts a blanket user preference for SwiftData. No project-specific need established for a global persistence preference.
- **SwiftLee SwiftUI Expert** (`4c6a97d15aa5e023538c3cb06b5192f241dd451d`): broader overlapping guidance plus executable Instruments capture/parser scripts. These legitimately invoke local profiling tools, but the scripts were not exhaustively audited or run; selected the smaller payload.
- **SwiftLee Concurrency** (`45fa49e4e0b2af4d43b1cb458903f8030ac993bd`): useful settings-first entry point, but broad references and strong task-isolation prescriptions need a separate correctness review; withheld in this conservative initial set.
- **Core Data Expert** (`855ca7d0df50e82b00c12881dd9cd23c19ef5f49`): specialized persistence coverage; deferred until a Core Data task warrants it.
- **Xcode Build Optimization** (`6bd7b596cd688b1127ded00e812b1b6937ec35d6`): `scripts/benchmark_builds.py` uses the caller's `--derived-data-path` as `dd_path` and recursively deletes it during cached-clean benchmarks (lines 241 and 245), without a local path ownership/containment guard. This appears to implement cache cleanup, not malicious intent, but a mistaken path could destroy unrelated files. It also runs project build phases. Did not install the pack or its dependent workflow pieces.
- **OpenAI Build iOS/macOS plugins** (`1e285826e604f66f7208f7ac4dba0fe8341d1f57`): broader build/run/signing/profiling workflows. Some iOS paths fetch additional tools or add a package dependency. Their runtime/dependency chains were not fully audited here, so no plugin installation or safety certification. The macOS `telemetry` skill describes local Logger instrumentation; the name alone is not evidence of exfiltration.
- **Krzysztof Zablocki's public rules**: read `general.md` and `rule-loading.md`. They impose frequent clarification, architectural preferences, and always-loaded rules while referring to files absent from the public pair. Poor fit for the user's existing workflow; no installation or paid-course access.
- **AppCreator**: the public landing page requires an email signup and advertises a newsletter. The actual skill payload was unavailable for inspection; no signup, download, or installation. Its safety remains unknown.

## Installation and verification

Used the bundled Codex skill-installer with explicit commit SHAs and destination `STOWED/agents/.agents/skills`. The existing `~/.agents` Stow symlink exposes these skills globally. Added their entries to `STOWED/agents/skills-lock.json` using the installed Skills CLI's folder-hash algorithm.

SwiftUI's upstream payload also contains a Claude-only wrapper with a directory symlink. GitHub ZIP extraction materialized that symlink as plain text. Removed only `.claude-plugin/plugin.json`, `skills/swiftui-pro/SKILL.md`, and the materialized `skills/swiftui-pro/references` file, plus their empty directories. The Codex `SKILL.md`, references, metadata, and assets are unchanged from the audited commit. This intentionally local packaging adjustment may be replaced by a future updater.

Verified installed file bytes against the pinned source, reference targets from each primary `SKILL.md`, absence of executable scripts/symlinks, valid PNG chunk CRCs with no trailing data, and Git whitespace checks. No Xcode app build, test run, signing, profiling, or runtime skill invocation was performed. Future updates require another source review; the existing updater lock is not an immutable commit pin.

No architecture diagram change: these additions use the existing managed-skills provisioning path.
