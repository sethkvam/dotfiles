# Dotfiles system overview

This view shows how tracked files become configuration on a workstation or an
optional remote host. It is a static repository view, not proof that an
installation path has run successfully.

```mermaid
flowchart TD
    developer["Developer or Codex"]
    repository["Git checkout of ~/.dotfiles"]

    developer -->|clone, review, edit| repository

    subgraph tracked["Tracked sources"]
        direction TB

        %% source[stowedPackages]: STOWED/**
        stowedPackages["STOWED package tree"]

        %% source[aiCreditsPackage]: STOWED/ai-credits/**, STOWED/tmux/.tmux.conf
        aiCreditsPackage["AI credit tracker package"]

        %% source[codexLimitWatchPackage]: STOWED/codex-limit-watch/**, _scripts/install-codex-limit-watch.py, _scripts/test-codex-limit-watch.py, _docs/codex-limit-watch.md
        codexLimitWatchPackage["Codex and Claude limit watcher"]


        %% source[_experiments_skill_catalog]: _experiments/skill-catalog/catalog.ts, _experiments/skill-catalog/activation.ts, _experiments/skill-catalog/versions.ts, _experiments/skill-catalog/consideration.ts, _experiments/skill-catalog/later-connector.ts, _experiments/skill-catalog/families.ts, _experiments/skill-catalog/configs.ts, _experiments/skill-catalog/schema.sql, _experiments/skill-catalog/static/**, _experiments/skill-catalog/README.md
        _experiments_skill_catalog["Experimental skill catalog and profile UI"]

        %% source[_experiments_skill_catalog_tests]: _experiments/skill-catalog/catalog.test.ts, _experiments/skill-catalog/later.test.ts, _experiments/skill-catalog/fixtures/**
        _experiments_skill_catalog_tests["Skill catalog fixture checks"]

        %% source[_scripts_context_stack]: _scripts/context-stack/context_stack.py, _scripts/context-stack/viewer.html, _scripts/context-stack/README.md, Makefile
        _scripts_context_stack["Context stack viewer"]

        %% source[_scripts_context_stack_tests]: _scripts/context-stack/test_context_stack.py
        _scripts_context_stack_tests["Context stack fixture checks"]

        %% source[_scripts_context_stack_capture_hook_py]: _scripts/context-stack/capture_hook.py, _templates/claude/settings.json, STOWED/agents/.codex/hooks.json
        _scripts_context_stack_capture_hook_py["Context stack Stop capture hook - live registration unverified"]

        %% source[stowRunner]: _scripts/stowfile.sh
        stowRunner["_scripts/stowfile.sh"]

        %% source[brewManifest]: homebrew/Brewfile
        brewManifest["homebrew/Brewfile"]

        %% source[toolManifests]: STOWED/mise/.config/mise/config.toml, STOWED/npm/global-packages.txt, STOWED/npm/bun-global-packages.txt, STOWED/npm/bunx-packages.txt
        toolManifests["Runtime and JavaScript tool manifests"]

        %% source[bunGlobalInstaller]: _scripts/bun-global-install.sh, STOWED/npm/bun-global-packages.txt
        bunGlobalInstaller["Bun global CLI restore"]

        %% source[bupdUpdater]: STOWED/zsh/.zshrc, _scripts/bupd-updates.sh, _scripts/test-bupd-updates.py
        bupdUpdater["Upfront approvals and staged tool updates"]

        %% source[homebrew_Brewfile_gum]: homebrew/Brewfile, _scripts/bupd-updates.sh
        homebrew_Brewfile_gum["Gum terminal checklists and confirmations"]

        %% source[codexEnvironment]: .codex/environments/environment.toml, _scripts/check.py, _scripts/test-*.py, _scripts/test-bash-guard.sh
        codexEnvironment["Codex worktree environment"]

        %% source[blender_mcp]: .gitmodules, blender_mcp (Git submodule)
        blender_mcp["Pinned Blender MCP submodule"]

        %% source[macosDefaults]: macos/macos.sh
        macosDefaults["macos/macos.sh"]

        %% source[keyboardLayout]: keyboard/iris-rev-4/iris_rev__4.layout.json
        keyboardLayout["Iris keyboard layout"]

        %% source[vpsRunbook]: _scripts/hetzner-vps/**, _docs/hetzner-vps-hardening-checklist.md
        vpsRunbook["Hetzner VPS scripts and runbook"]

        %% source[_docs_hetzner_vps_agent_coding_plan_md]: _docs/hetzner-vps-agent-coding-plan.md, _docs/hetzner-vps-agent-coding-research.md
        _docs_hetzner_vps_agent_coding_plan_md["VPS development and browser guidance"]

        %% source[_scripts_render_hetzner_vps_ts]: _scripts/render-hetzner-vps.ts, _docs/hetzner-vps.html
        _scripts_render_hetzner_vps_ts["Manual Hetzner guide render and freshness check"]

        %% source[_docs_setup_md]: _docs/setup.md
        _docs_setup_md["macOS setup guide"]

        %% source[_templates_host_config]: _templates/**, STOWED/git/.gitconfig.local.example
        _templates_host_config["Local settings seeds"]

        %% source[_scripts_brewfile_helpers]: _scripts/brewfile-install.sh, _scripts/brewfile-update.sh
        _scripts_brewfile_helpers["Brewfile install and atomic export"]
    end

    %% source[_scripts_plannotator_install_sh]: _scripts/plannotator-install.sh
    _scripts_plannotator_install_sh["Manual Plannotator runtime restore"]
    %% source[STOWED_agents_plannotator]: STOWED/agents/.local/bin/plannotator, STOWED/agents/.codex/skills/plannotator*/**, STOWED/agents/.local/share/plannotator/**
    STOWED_agents_plannotator["Plannotator skills and launcher"]
    plannotatorTargets["Local Codex skills and pinned runtime"]
    repository --> _scripts_plannotator_install_sh
    repository --> STOWED_agents_plannotator
    _scripts_plannotator_install_sh -->|checksum and provenance| plannotatorTargets
    STOWED_agents_plannotator -->|Stow launcher and helper skills| plannotatorTargets

    skillCatalogRuntime["Bun SQLite and manual loopback UI"]
    skillCatalogState["Private skill catalog, candidate reviews, profiles, and apply backups"]
    skillCatalogPlan["Reviewed activation preview"]
    %% source[skillCatalogTargets]: _experiments/skill-catalog/activation.ts, _experiments/skill-catalog/catalog.ts, _experiments/skill-catalog/configs.ts
    skillCatalogTargets["Local skill links, visibility settings, and agent instruction or config files"]
    repository --> _experiments_skill_catalog
    repository --> _experiments_skill_catalog_tests
    _experiments_skill_catalog -->|manual invocation| skillCatalogRuntime
    _experiments_skill_catalog_tests -->|synthetic verification| skillCatalogRuntime
    skillCatalogRuntime -->|import and profile edits| skillCatalogState

    contextStackRuntime["Read-only loopback page of each agent's first request"]
    %% source[contextStackInputs]: _scripts/context-stack/context_stack.py
    contextStackInputs["Home and repository agent config, ~/.codex/sessions rollouts, ~/.claude/projects transcripts"]
    %% source[contextStackSnapshots]: _scripts/context-stack/context_stack.py, Makefile
    contextStackSnapshots["Scrubbed drift snapshots under ~/.local/state/context-stack"]
    repository --> _scripts_context_stack
    repository --> _scripts_context_stack_tests
    _scripts_context_stack -->|make context-stack| contextStackRuntime
    _scripts_context_stack_tests -->|synthetic verification| contextStackRuntime
    contextStackInputs -->|read only, redacted| contextStackRuntime
    _scripts_context_stack -->|make context-stack-snapshot| contextStackSnapshots
    _scripts_context_stack_capture_hook_py -->|agent Stop hook, once per session| contextStackSnapshots
    %% source[contextStackCabinetCost]: _scripts/context-stack/context_stack.py, Makefile, _experiments/skill-catalog/catalog.ts
    contextStackCabinetCost["Per-skill context cost JSON in the cabinet's ignored data folder"]
    _scripts_context_stack -->|make cabinet-context-cost| contextStackCabinetCost
    contextStackCabinetCost -->|read only, manual refresh| skillCatalogRuntime
    skillCatalogState -->|read only, skill ids for links| contextStackRuntime
    skillCatalogRuntime -->|review only| skillCatalogPlan
    skillCatalogRuntime -->|explicit apply, edit, or undo| skillCatalogTargets

    repository --> tracked

    subgraph runtimeInputs["Runtime inputs not managed by this repository"]
        direction TB
        %% source[skillCatalogRoots]: _experiments/skill-catalog/catalog.ts, STOWED/agents/skills-lock.json
        skillCatalogRoots["Global and project skill roots, plugin records, lockfiles, and visibility settings"]
        %% source[_experiments_skill_catalog_github]: _experiments/skill-catalog/versions.ts, _experiments/skill-catalog/README.md
        _experiments_skill_catalog_github["GitHub repository trees, commits, and releases"]
        %% source[_experiments_skill_catalog_later_collector]: _experiments/skill-catalog/later-connector.ts, _experiments/skill-catalog/consideration.ts, _experiments/skill-catalog/README.md
        _experiments_skill_catalog_later_collector["Owner-selected Later collector and category - live import unverified"]
        nativeUsageMetadata["Codex and OpenCode local metadata"]
        codexAccountMeter["Authenticated Codex account meter"]
        %% source[STOWED_codex_limit_watch_claude]: STOWED/codex-limit-watch/.local/lib/codex-limit-watch/codex_limit_watch.py
        STOWED_codex_limit_watch_claude["Claude usage endpoint and login Keychain"]
        %% source[STOWED_codex_limit_watch_news]: STOWED/codex-limit-watch/.local/lib/codex-limit-watch/codex_limit_watch.py
        STOWED_codex_limit_watch_news["Official OpenAI changelog RSS"]
        %% source[STOWED_codex_limit_watch_forecast]: STOWED/codex-limit-watch/.local/lib/codex-limit-watch/codex_limit_watch.py, _docs/codex-limit-watch.md
        STOWED_codex_limit_watch_forecast["ResetBeacon public extra-reset forecast"]
        ntfyPushService["ntfy.sh and iPhone subscription"]
        %% source[tailscaleServeRoute]: _docs/codex-limit-watch.md
        tailscaleServeRoute["Private tailscale serve route to the portal - manual setup"]
    end

    subgraph consumers["Provisioning and validation tools"]
        direction TB
        gnuStow["GNU Stow"]
        %% source[_scripts_link_agent_skills_py]: _scripts/link-agent-skills.py, _scripts/stowfile.sh, STOWED/agents/.stow-local-ignore, _scripts/test-stowfile.py
        _scripts_link_agent_skills_py["Skill directory link helper"]
        %% source[_scripts_local_config_py]: _scripts/local-config.py
        _scripts_local_config_py["Local config seed and migration"]
        %% source[_scripts_local_config_drift_check_py]: _scripts/local-config-drift-check.py, _scripts/test-local-config-drift-check.py
        _scripts_local_config_drift_check_py["Read-only Codex and Claude seed drift check"]
        %% source[STOWED_agents_bash_guard_claude]: _templates/claude/settings.json, STOWED/agents/.local/share/bash-guard/bash-guard.sh, _docs/agent-dev-hardening-operating-guide.md
        STOWED_agents_bash_guard_claude["Claude Code"]
        packageManagers["Homebrew, mise, Bun, npm, bunx, and uv"]
        codexWorktree["Codex managed worktree"]
        %% source[gitmodules_tool]: .gitmodules
        gitmodules_tool["Git submodule commands"]
        macosDefaultsCli["macOS defaults CLI"]
        via["VIA keyboard configurator"]
        vpsOperator["Guarded operator workflow"]
        %% source[_docs_hetzner_vps_agent_coding_plan_md_browser]: _docs/hetzner-vps-agent-coding-plan.md, _docs/hetzner-vps-hardening-checklist.md
        _docs_hetzner_vps_agent_coding_plan_md_browser["T3 remote browser or Playwright CLI - agent proof pending"]
        %% source[_docs_hetzner_vps_agent_coding_plan_md_t3]: _docs/hetzner-vps-agent-coding-plan.md, _docs/hetzner-vps-hardening-checklist.md
        _docs_hetzner_vps_agent_coding_plan_md_t3["T3 user service with Claude and Codex - manual setup"]
        aiCreditsRuntime["Python and SQLite credit estimator"]
        codexLimitWatchRuntime["Installed Python watcher and user launchd job"]
        %% source[STOWED_codex_limit_watch_portal]: STOWED/codex-limit-watch/.local/lib/codex-limit-watch/limit_watch_portal.py, STOWED/codex-limit-watch/.local/lib/codex-limit-watch/web/**, STOWED/codex-limit-watch/Library/LaunchAgents/com.kvams.codex-limit-watch.web.plist
        STOWED_codex_limit_watch_portal["Installed loopback notification portal and KeepAlive launchd job"]
        %% source[_scripts_install_codex_limit_watch_py]: _scripts/install-codex-limit-watch.py
        _scripts_install_codex_limit_watch_py["Manual watcher install and reload"]
    end

    stowRunner -->|selects packages| stowedPackages
    stowRunner -->|selects package| aiCreditsPackage
    stowRunner -->|preflight and expose skills| _scripts_link_agent_skills_py
    stowedPackages -->|input| gnuStow
    stowedPackages -->|authored skill folders| _scripts_link_agent_skills_py
    aiCreditsPackage -->|input| gnuStow
    codexLimitWatchPackage -->|versioned inputs| _scripts_install_codex_limit_watch_py
    brewManifest -->|manifest| packageManagers
    _scripts_brewfile_helpers -->|install or parse export| packageManagers
    _scripts_brewfile_helpers -->|promote successful export| brewManifest
    _templates_host_config -->|seed missing files| _scripts_local_config_py
    _templates_host_config -->|chosen keys| _scripts_local_config_drift_check_py
    toolManifests -->|manual runtime and CLI restore| packageManagers
    bunGlobalInstaller -->|manual exact restore| packageManagers
    bupdUpdater -->|approved updates| packageManagers
    bupdUpdater -->|updates exact pins| toolManifests
    bupdUpdater -->|review and confirm| homebrew_Brewfile_gum
    packageManagers -->|Homebrew installs| homebrew_Brewfile_gum
    codexEnvironment -->|setup and actions| codexWorktree
    blender_mcp -->|manual init or update| gitmodules_tool
    macosDefaults -->|manual script| macosDefaultsCli
    keyboardLayout -->|manual import| via
    vpsRunbook -->|dry run, then apply| vpsOperator
    vpsRunbook -->|runbook Markdown| _scripts_render_hetzner_vps_ts
    _docs_hetzner_vps_agent_coding_plan_md -->|plan Markdown| _scripts_render_hetzner_vps_ts
    %% source[_docs_hetzner_vps_html]: _docs/hetzner-vps.html
    _docs_hetzner_vps_html["Offline Hetzner guide in a local browser"]
    _scripts_render_hetzner_vps_ts -->|Bun Markdown, manual refresh| _docs_hetzner_vps_html
    _docs_hetzner_vps_agent_coding_plan_md -.->|manual setup and browser gate| _docs_hetzner_vps_agent_coding_plan_md_browser
    _docs_hetzner_vps_agent_coding_plan_md -.->|manual install and sign-in| _docs_hetzner_vps_agent_coding_plan_md_t3

    subgraph targets["Managed targets"]
        direction TB
        %% source[home_local_config]: _scripts/local-config.py, _templates/**
        home_local_config["Local Codex and Claude settings and overrides"]
        homeLinks["Home-directory symlinks"]
        %% source[agentConfig]: STOWED/agents/**, _scripts/link-agent-skills.py
        agentConfig["Codex, Claude Code, OpenCode, skills, hooks, and Bash guard"]
        shellConfig["Shell, Git, SSH, tmux, editor, and runtime config"]
        localTools["Local applications and CLI tools"]
        worktreeChecks["Read-only prerequisites and Dotfiles validation"]
        %% source[blender_mcp_checkout]: .gitmodules, blender_mcp (Git submodule)
        blender_mcp_checkout["Blender MCP checkout"]
        macosHost["macOS user defaults"]
        keyboardFirmware["Keyboard layout state"]
        remoteVps["Remote Ubuntu VPS"]
        usageLedger["Metadata-only usage ledger"]
        creditStatus["tmux and optional SwiftBar status"]
        codexResetAlert["Mac and iPhone limit notifications"]
        %% source[codexLimitWatchLocalState]: STOWED/codex-limit-watch/.local/lib/codex-limit-watch/codex_limit_watch.py, _docs/codex-limit-watch.md
        codexLimitWatchLocalState["Private rules.json and sent-alert log"]
    end

    gnuStow -->|creates or refreshes| homeLinks
    _scripts_link_agent_skills_py -->|whole skill folders and backups| homeLinks
    homeLinks --> agentConfig
    homeLinks --> shellConfig
    packageManagers -->|installs or updates| localTools
    codexWorktree -->|runs| worktreeChecks
    gitmodules_tool -->|retrieves pinned revision| blender_mcp_checkout
    macosDefaultsCli -->|writes| macosHost
    via -->|applies| keyboardFirmware
    vpsOperator -->|applies with stop/go gates| remoteVps
    _docs_hetzner_vps_agent_coding_plan_md_browser -.->|coder and loopback app - unverified| remoteVps
    _docs_hetzner_vps_agent_coding_plan_md_t3 -.->|coder service and T3 Connect - manual| remoteVps
    nativeUsageMetadata -->|read only| aiCreditsRuntime
    skillCatalogRoots -->|read only| skillCatalogRuntime
    _experiments_skill_catalog_later_collector -->|read only, explicit candidate import| skillCatalogRuntime
    _experiments_skill_catalog_github -->|read only, explicit update check| skillCatalogRuntime
    homeLinks -->|command and rates| aiCreditsRuntime
    aiCreditsRuntime -->|writes locally| usageLedger
    aiCreditsRuntime -->|renders estimate| creditStatus
    codexAccountMeter -->|read only| codexLimitWatchRuntime
    STOWED_codex_limit_watch_claude -->|read only| codexLimitWatchRuntime
    STOWED_codex_limit_watch_news -->|hourly public read| codexLimitWatchRuntime
    STOWED_codex_limit_watch_forecast -->|public read every 15 minutes| codexLimitWatchRuntime
    _scripts_install_codex_limit_watch_py -->|durable copy and login startup| codexLimitWatchRuntime
    _scripts_install_codex_limit_watch_py -->|durable copy and login startup| STOWED_codex_limit_watch_portal
    STOWED_codex_limit_watch_portal -->|validated, revision-checked rules| codexLimitWatchLocalState
    codexLimitWatchLocalState -->|rules each check| codexLimitWatchRuntime
    codexLimitWatchRuntime -->|sent and muted alerts| codexLimitWatchLocalState
    tailscaleServeRoute -.->|owner login only - manual| STOWED_codex_limit_watch_portal
    codexLimitWatchRuntime -->|local notification| codexResetAlert
    codexLimitWatchRuntime -->|reset, timing, news, advisory and health| ntfyPushService
    ntfyPushService -->|pushes| codexResetAlert

    _docs_setup_md -->|manual sequence| stowRunner
    _docs_setup_md -->|manual restore| _scripts_brewfile_helpers
    _docs_setup_md -->|manual initialization| _scripts_local_config_py
    _scripts_local_config_py -->|seed or detach with backup| home_local_config
    _docs_setup_md -->|manual drift review| _scripts_local_config_drift_check_py
    home_local_config -->|reads settings| _scripts_local_config_drift_check_py
    home_local_config -->|native permissions and Bash hook| STOWED_agents_bash_guard_claude
    agentConfig -->|shared guard via Stow| STOWED_agents_bash_guard_claude

    classDef manual fill:#eef6ff,stroke:#0969da,color:#082f49;
    class _docs_hetzner_vps_agent_coding_plan_md,_docs_hetzner_vps_agent_coding_plan_md_browser,_docs_hetzner_vps_agent_coding_plan_md_t3 manual;
    class _docs_setup_md,_scripts_local_config_py,_scripts_local_config_drift_check_py,bunGlobalInstaller,macosDefaults,keyboardLayout,vpsRunbook,_scripts_render_hetzner_vps_ts,macosDefaultsCli,via,vpsOperator,creditStatus,codexLimitWatchRuntime,codexResetAlert,STOWED_codex_limit_watch_portal,tailscaleServeRoute manual;
```

## Scope and evidence

[X-bookmarks](../zzzz_Archive/x-bookmarks/README.md) is archived and excluded from active provisioning.
Local Markdown work records live under `.scratch/`; they are repository inputs for manual agent work.

Later lives in [sethkvam/later](https://github.com/sethkvam/later) and is provisioned
separately. The cabinet can read its same-user collector to import selected links
as review candidates; this repository does not manage Later's runtime or data.
Its former `apps/ReadingList` location is documented in the
[migration archive](../zzzz_Archive/reading-list/README.md).

iMessage Todo, `todo-shortlist`, and the native Inbox app were retired on
2026-10-02. Their [source archive](../zzzz_Archive/imessage-todo/README.md) is
outside active provisioning and validation.

The [issue workbench archive](../zzzz_Archive/issue-workbench/README.md) contains
the retired TUI, web reviewer, guides, fixtures, and tests. It is also outside
active provisioning and validation as of 2026-10-03.

| Area                | Source of truth                                         | What the diagram claims                                                                                                                                            |
| ------------------- | ------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Home configuration  | `STOWED/**`, `_scripts/stowfile.sh`, `_scripts/link-agent-skills.py`, `_scripts/local-config.py`, `_templates/**` | GNU Stow links shared defaults, authored hooks, profiles, source, and the shell theme with real runtime directories. The skill helper exposes complete skill folders, backs up matching legacy link trees, and preserves local content. The local config helper seeds missing settings and detaches legacy config links with backups. |
| Local tools         | `homebrew/Brewfile`, mise config, JavaScript tool manifests, and `_scripts/bun-global-install.sh` | The Brewfile declares Homebrew packages plus persistent npm and uv tools; mise declares Bun and language runtimes; an exact Bun-global manifest has a manual restore script; the npm list is reference-only and the on-demand JavaScript list documents manual invocations. Brewfile helpers install without upgrades and promote only successful, parsed exports. None proves installation on a host. |
| Codex worktrees     | `.codex/environments/environment.toml`, `_scripts/check.py`, `_scripts/test-*.py`, `_scripts/test-bash-guard.sh` | New managed worktrees check prerequisites. Validate checks tracked AI-credit sources, submodule metadata, shell syntax/lint, guard fixtures, the tracker's Go vet and tests, and all Dotfiles Python suites; skipped tests fail the aggregate check. Blender and host acceptance remain separate. |
| Blender MCP | `.gitmodules`, `blender_mcp` Git submodule | Git initializes the pinned private `sethkvam/blender_mcp` development copy, derived from Blender Lab upstream. Its locked Python environment and unit/integration checks are separate manual steps documented in `_docs/validation.md`. |
| AI credit estimate  | `STOWED/ai-credits/**`, `STOWED/tmux/.tmux.conf`        | Stow exposes a local metadata collector and tmux renderer; SwiftBar activation remains an explicit host choice.                                                    |
| Codex limit alert   | [`_docs/codex-limit-watch.md`](../codex-limit-watch.md), `STOWED/codex-limit-watch/**`, `_scripts/test-codex-limit-watch.py`, `_scripts/install-codex-limit-watch.py` | The dedicated installer copies a durable runtime and enables two user LaunchAgents at login: the watcher polls Codex and Claude every minute, official RSS hourly, and ResetBeacon's public forecast every 15 minutes for third-party advisories; the portal serves Horizon, Settings and Pocket on 127.0.0.1:8779. Optional private rules.json filters, prioritizes and quiet-holds alerts through one `would_send` filter, and a private delivery log records sent and muted alerts. Phone access through `tailscale serve` and the owner's login is a manual step. Private ntfy configuration and account credentials remain local; fixture checks are separate from live account, reboot, and physical-iPhone proof. |
| Skill catalog experiment | `_experiments/skill-catalog/**` | Manually run Bun imports designated global and project skill roots and plugin install records into private ignored SQLite state, classifying local customization from lockfile hashes. An explicit update check reads GitHub metadata to compare installed and upstream skill folders. The loopback UI shows each agent's current skills, saves them as profiles, previews resets and profile applies, and explicitly writes local links, visibility settings, and listed AGENTS.md, CLAUDE.md, and settings files with durable backups and Undo. Copies of one skill fold when identical or provably older without local edits. The Library reads the context stack's per-skill cost file, refreshed manually, to show each agent's catalog-line tokens. A separate consideration page imports selected links from one Later category over a read-only collector adapter, preserving review notes and keeping candidates outside activation. Synthetic socket, temporary-home apply/undo, and browser checks cover the implementation; real-library import, host adoption, and fresh agent-session loading remain pending. |
| Context stack viewer | `_scripts/context-stack/**`, `Makefile` | `make context-stack` serves a read-only loopback page that scans both agents' home and repository configuration, decodes the newest Codex rollout and Claude Code transcript for the directory, links each injected block to the file it came from, and diffs the two agents file by file. Composition and timeline numbers come from the recorded requests and the agents' own usage records; a pasted Claude `/context` report overlays measured counts. Settings are redacted and the generated page is gitignored. `make context-stack-snapshot` saves a scrubbed snapshot with digests and token counts but no file or block text under `~/.local/state/context-stack/snapshots/<repo>/`, and `make context-stack-diff` reports totals, source, catalog, tool, and segment drift between two snapshots. `_scripts/context-stack/capture_hook.py`, registered as a `Stop` hook in the Claude Code seed and the Stow-linked Codex `hooks.json`, takes that snapshot once per session after its first turn, skips identical ones, keeps 200 per repository, and loads a `/context` report the session recorded in its transcript. Skill rows link to the cabinet's Library using ids read from the cabinet database in read-only mode, and `make cabinet-context-cost` writes per-skill catalog cost JSON into the cabinet's ignored `data/` folder. Fixture checks cover discovery, classification, linking, redaction, snapshot diffs, the hook, and the cabinet links; the phone layout, Codex tool definitions before CLI 0.164, and the hook's live registration on an existing host remain unverified. |
| Host-specific setup | `macos/`, `keyboard/`, `_scripts/hetzner-vps/`          | These are separate, operator-invoked paths rather than one automatic installer.                                                                                    |
| VPS field guide | `_docs/hetzner-vps-agent-coding-plan.md`, `_docs/hetzner-vps-hardening-checklist.md`, `_scripts/render-hetzner-vps.ts`, `_docs/hetzner-vps.html` | Manual Bun Markdown rendering embeds both guides into one offline HTML file. `--check` verifies source freshness; browser checkmarks are personal local state. |
| VPS browser feedback | `_docs/hetzner-vps-agent-coding-plan.md`, `_docs/hetzner-vps-hardening-checklist.md`, `_docs/hetzner-vps-agent-coding-research.md` | Manual development guidance uses T3's remote browser or standalone Playwright CLI with a loopback app as `coder`. The actual VPS agent must inspect, interact, diagnose, fix, and verify the app. Agent/browser acceptance is separate from installation; hardening scripts do not configure this workflow. |
| Independent T3 host | `_docs/hetzner-vps-agent-coding-plan.md`, `_docs/hetzner-vps-hardening-checklist.md` | Manual native installs provide T3, Claude Code, and Codex under `coder`. A systemd user service binds T3 to loopback, and T3 Connect provides remote access. Provider authentication, phone access, browser operation, and startup after reboot have separate verification gates. |
| Setup and local ownership | `_docs/setup.md`, `_scripts/local-config.py`, `_scripts/local-config-drift-check.py`, `_templates/**`, package ignore files | One manual macOS setup path covers runtime restoration, Stow, tracked settings, and untracked local overrides. The read-only drift checker compares Codex and Claude home settings with their seeds. Initial copies, migration, and drift reports are fixture-tested; a full fresh macOS installation remains unverified. |
| Claude Bash safeguards | `_templates/claude/settings.json`, `STOWED/agents/.local/share/bash-guard/bash-guard.sh`, `_docs/agent-dev-hardening-operating-guide.md` | A local settings seed registers the Stow-installed shared guard and native permissions. Existing hosts need a deliberate local merge. Fixtures and bounded CLI checks verified the local setup on this Mac; fresh installations and other project policies remain operator checks. |

## Refresh contract

Review this diagram when a change affects any of these paths:

- `STOWED/` package boundaries;
- `_scripts/stowfile.sh`, package manifests, or host setup scripts;
- `.codex/environments/environment.toml`;
- a managed target or the direction of a configuration flow.

Use this refresh prompt from the repository root:

```text
Review _docs/architecture/system-overview.md against the tracked repository.
Update only relationships that changed. Preserve the diagram's configuration
and provisioning abstraction level, stable node IDs, source comments, manual
and unfinished labels, and existing styling. Do not infer runtime state or
claim that an unexecuted script works. Validate the Mermaid diagram afterward.
```

Validate locally with:

```bash
bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md
```

The validator uses the globally installed `mmdc` from
`STOWED/npm/bun-global-packages.txt` and reuses a supported local Chrome,
Chromium, or Edge binary when it can find one. Restore all tracked global Bun
tools with:

```bash
bash _scripts/bun-global-install.sh
```

No hook or CI job regenerates this file. That keeps architecture changes
reviewable and avoids granting an automated agent write credentials for a
small, manually maintained repository.
