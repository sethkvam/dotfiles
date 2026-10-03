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

        %% source[xBookmarksPackage]: STOWED/x-bookmarks/**, _scripts/test-x-bookmarks.py
        xBookmarksPackage["X bookmark importer package"]

        %% source[imessageTodoImporter]: STOWED/agents/.local/bin/imessage-todo, STOWED/agents/.local/share/imessage-todo/**, _scripts/test-imessage-todo-ingest.py
        imessageTodoImporter["Selective iMessage todo importer"]

        %% source[todoShortlistSource]: STOWED/agents/.local/bin/todo-shortlist, STOWED/agents/.local/share/imessage-todo/shortlist.py, _scripts/test-todo-shortlist.py
        todoShortlistSource["Local or GitHub public-link shortlist"]

        %% source[issueWorkbenchTui]: STOWED/agents/.local/bin/issue-workbench-tui, STOWED/agents/.local/share/issue-workbench-tui/**, _scripts/test-issue-workbench-tui.py
        issueWorkbenchTui["Review-first issue workbench TUI"]

        %% source[issueWorkbenchWeb]: STOWED/agents/.local/bin/issue-workbench-web, STOWED/agents/.local/share/issue-workbench-web/**, _scripts/test-issue-workbench-web.py
        issueWorkbenchWeb["Loopback issue workbench"]

        %% source[_experiments_skill_catalog]: _experiments/skill-catalog/catalog.ts, _experiments/skill-catalog/activation.ts, _experiments/skill-catalog/schema.sql, _experiments/skill-catalog/static/**, _experiments/skill-catalog/README.md
        _experiments_skill_catalog["Experimental skill catalog and profile UI"]

        %% source[_experiments_skill_catalog_tests]: _experiments/skill-catalog/catalog.test.ts
        _experiments_skill_catalog_tests["Skill catalog fixture checks"]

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
    skillCatalogState["Private skill catalog, profiles, and apply backups"]
    skillCatalogPlan["Reviewed activation preview"]
    %% source[skillCatalogTargets]: _experiments/skill-catalog/activation.ts, _experiments/skill-catalog/catalog.ts
    skillCatalogTargets["Local skill links and host or project visibility settings"]
    repository --> _experiments_skill_catalog
    repository --> _experiments_skill_catalog_tests
    _experiments_skill_catalog -->|manual invocation| skillCatalogRuntime
    _experiments_skill_catalog_tests -->|synthetic verification| skillCatalogRuntime
    skillCatalogRuntime -->|import and profile edits| skillCatalogState
    skillCatalogRuntime -->|review only| skillCatalogPlan
    skillCatalogRuntime -->|explicit apply or undo| skillCatalogTargets

    %% source[STOWED_agents_imessage_inbox]: STOWED/agents/.local/share/imessage-todo/inbox.py, STOWED/agents/.local/share/imessage-todo/schema.sql, STOWED/agents/.local/share/imessage-todo/promotion.py, STOWED/agents/.local/share/imessage-todo/migration.py
    STOWED_agents_imessage_inbox["Approved-item inbox source and schema"]
    %% source[STOWED_agents_imessage_app]: STOWED/agents/.local/share/imessage-todo/app.py, STOWED/agents/.local/share/imessage-todo/static/**, STOWED/agents/.local/share/imessage-todo/requirements.lock
    STOWED_agents_imessage_app["Inbox app and locked web runtime"]
    %% source[STOWED_agents_imessage_cli]: STOWED/agents/.local/share/imessage-todo/inbox_cli.py
    STOWED_agents_imessage_cli["Manual setup, login, and cutover commands"]
    %% source[_scripts_test_imessage_inbox]: _scripts/test-imessage-todo-inbox.py, _scripts/test-imessage-todo-app.py, _scripts/test-imessage-todo-migration.py, _scripts/test-imessage-todo-promotion.py, _scripts/test-imessage-todo-local-review.py, _scripts/test-imessage-todo-cli.py, _scripts/check.py, _scripts/test-imessage-todo-browser.js, _scripts/test-imessage-todo-review-browser.js
    _scripts_test_imessage_inbox["Synthetic inbox acceptance checks"]
    inboxPython["Python SQLite CLI and FastAPI loopback service"]
    inboxOwnedState["Private authoritative inbox and backups"]
    inboxLogin["User LaunchAgent - manual activation"]
    inboxServe["Private Tailscale HTTPS - operator configuration"]
    inboxDevices["Mac and iPhone browsers - live checks pending"]
    repository --> STOWED_agents_imessage_inbox
    repository --> STOWED_agents_imessage_app
    repository --> STOWED_agents_imessage_cli
    STOWED_agents_imessage_inbox -->|shared operations| inboxPython
    STOWED_agents_imessage_app -->|explicit dependency setup| inboxPython
    STOWED_agents_imessage_cli -->|generates and installs| inboxLogin
    inboxLogin -->|starts at login| inboxPython
    inboxPython -->|atomic local receipts| inboxOwnedState
    inboxDevices -->|owner authenticated HTTPS| inboxServe
    inboxServe -->|loopback proxy| inboxPython
    imessageTodoRuntime -->|confirmed local mode| inboxOwnedState
    inboxOwnedState -->|local mode read| todoShortlistRuntime
    inboxPython -->|separately confirmed publication| engineeringIssueAccess
    _scripts_test_imessage_inbox -->|fixtures only| inboxPython
    repository --> _scripts_test_imessage_inbox

    %% source[apps_Inbox_project]: apps/Inbox/Inbox.xcodeproj/project.pbxproj, apps/Inbox/generate-project.py, apps/Inbox/Core/**, apps/Inbox/UI/**, apps/Inbox/macOS/**, apps/Inbox/scripts/build.sh
    apps_Inbox_project["Shared Inbox and native platform sources"]
    %% source[apps_Inbox_tests]: apps/Inbox/Tests/**, apps/Inbox/UITests/**, apps/Inbox/WatchUITests/**, apps/Inbox/scripts/check.sh, _scripts/test-imessage-todo-native-integration.py
    apps_Inbox_tests["Swift delivery, HTTP and native UI checks"]
    apps_Inbox_xcode["Xcode build and simulator tools"]
    apps_Inbox_phone["iPhone app - signed-device check pending"]
    apps_Inbox_watch["Watch companion - paired-device check pending"]
    apps_Inbox_mac["Native Mac client - live connection check pending"]
    repository --> apps_Inbox_project
    apps_Inbox_project -->|manual build and signing| apps_Inbox_xcode
    apps_Inbox_tests -->|synthetic verification| apps_Inbox_xcode
    apps_Inbox_xcode -->|install| apps_Inbox_phone
    apps_Inbox_xcode -->|install| apps_Inbox_watch
    apps_Inbox_xcode -->|local build| apps_Inbox_mac
    apps_Inbox_watch -->|queued actions via WatchConnectivity| apps_Inbox_phone
    apps_Inbox_phone -->|receipts and recent items| apps_Inbox_watch
    apps_Inbox_phone -->|owner authenticated HTTPS| inboxServe
    apps_Inbox_mac -->|owner authenticated HTTPS| inboxServe

    repository --> tracked

    subgraph runtimeInputs["Runtime inputs not managed by this repository"]
        direction TB
        %% source[skillCatalogRoots]: _experiments/skill-catalog/catalog.ts, STOWED/agents/skills-lock.json
        skillCatalogRoots["Selected local skill roots and visibility settings"]
        nativeUsageMetadata["Codex and OpenCode local metadata"]
        codexAccountMeter["Authenticated Codex account meter"]
        %% source[STOWED_codex_limit_watch_claude]: STOWED/codex-limit-watch/.local/lib/codex-limit-watch/codex_limit_watch.py
        STOWED_codex_limit_watch_claude["Claude usage endpoint and login Keychain"]
        %% source[STOWED_codex_limit_watch_news]: STOWED/codex-limit-watch/.local/lib/codex-limit-watch/codex_limit_watch.py
        STOWED_codex_limit_watch_news["Official OpenAI changelog RSS"]
        ntfyPushService["ntfy.sh and iPhone subscription"]
        xBookmarkAccess["X OAuth app, credits, and bookmarks"]
        messagesHistory["Selected local Messages history"]
        githubTodoAccess["GitHub CLI auth and private todo repository"]
        %% source[linearTodoAccess]: STOWED/agents/.local/share/imessage-todo/ingest.py, _docs/imessage-todo-ingestion.md
        linearTodoAccess["Team-scoped Linear API key and personal team"]
        %% source[xPostPreviewAccess]: STOWED/agents/.local/share/imessage-todo/ingest.py, _docs/imessage-todo-ingestion.md
        xPostPreviewAccess["Public X oEmbed endpoint"]
        %% source[todoShortlistModel]: STOWED/agents/.local/share/imessage-todo/shortlist.py
        todoShortlistModel["OpenAI API key and Responses endpoint"]
        engineeringIssueAccess["GitHub CLI auth and dotfiles engineering tracker"]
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
        _docs_hetzner_vps_agent_coding_plan_md_browser["Codex and headless Chromium via Playwright CLI - live proof pending"]
        aiCreditsRuntime["Python and SQLite credit estimator"]
        codexLimitWatchRuntime["Installed Python watcher and user launchd job"]
        %% source[_scripts_install_codex_limit_watch_py]: _scripts/install-codex-limit-watch.py
        _scripts_install_codex_limit_watch_py["Manual watcher install and reload"]
        xBookmarksRuntime["Python importer, xurl, and GitHub CLI"]
        imessageTodoRuntime["Python, SQLite, fzf, and selected issue client"]
        %% source[todoShortlistRuntime]: STOWED/agents/.local/share/imessage-todo/shortlist.py
        todoShortlistRuntime["Manual Python shortlist with local or GitHub reads"]
        issueWorkbenchRuntime["Python curses, GitHub CLI, Git, and interactive Codex"]
        issueWorkbenchWebRuntime["Loopback Python, SQLite, Git, and GitHub CLI"]
    end

    stowRunner -->|selects packages| stowedPackages
    stowRunner -->|selects package| aiCreditsPackage
    stowRunner -->|selects package| xBookmarksPackage
    stowRunner -->|preflight and expose skills| _scripts_link_agent_skills_py
    stowedPackages -->|input| gnuStow
    stowedPackages -->|authored skill folders| _scripts_link_agent_skills_py
    aiCreditsPackage -->|input| gnuStow
    codexLimitWatchPackage -->|versioned inputs| _scripts_install_codex_limit_watch_py
    xBookmarksPackage -->|input| gnuStow
    todoShortlistSource -->|input| gnuStow
    imessageTodoImporter -->|input| gnuStow
    issueWorkbenchTui -->|input| gnuStow
    issueWorkbenchWeb -->|input| gnuStow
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

    subgraph targets["Managed targets"]
        direction TB
        %% source[home_local_config]: _scripts/local-config.py, _templates/**
        home_local_config["Local Codex and Claude settings and overrides"]
        homeLinks["Home-directory symlinks"]
        agentConfig["Codex, OpenCode, skills, hooks, and Bash guard"]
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
        todoInbox["Private GitHub todo issues"]
        %% source[linearTodoInbox]: STOWED/agents/.local/share/imessage-todo/ingest.py, _docs/imessage-todo-ingestion.md
        linearTodoInbox["Personal Linear todo issues"]
        xBookmarkReceipts["Local bookmark ID receipts"]
        %% source[todoShortlistReceipts]: STOWED/agents/.local/share/imessage-todo/shortlist.py
        todoShortlistReceipts["Local UUID or legacy issue assessment receipts"]
        imessageTodoReceipts["Local hashed decisions and issue receipts"]
        %% source[issueWorkbenchHandoff]: STOWED/agents/.local/share/issue-workbench-tui/workbench.py, docs/agents/issue-workbench-tui.md
        issueWorkbenchHandoff["Isolated issue worktree and draft-PR handoff"]
        %% source[issueWorkbenchWebState]: STOWED/agents/.local/share/issue-workbench-web/app.py, docs/agents/issue-workbench-web-sqlite.md
        issueWorkbenchWebState["Private disposable issue cache and handoff packets"]
        %% source[issueWorkbenchWebHandoff]: STOWED/agents/.local/share/issue-workbench-web/app.py, docs/agents/issue-workbench-web-sqlite.md
        issueWorkbenchWebHandoff["Operator-reviewed isolated issue worktrees"]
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
    nativeUsageMetadata -->|read only| aiCreditsRuntime
    skillCatalogRoots -->|read only| skillCatalogRuntime
    homeLinks -->|command and rates| aiCreditsRuntime
    aiCreditsRuntime -->|writes locally| usageLedger
    aiCreditsRuntime -->|renders estimate| creditStatus
    codexAccountMeter -->|read only| codexLimitWatchRuntime
    STOWED_codex_limit_watch_claude -->|read only| codexLimitWatchRuntime
    STOWED_codex_limit_watch_news -->|hourly public read| codexLimitWatchRuntime
    _scripts_install_codex_limit_watch_py -->|durable copy and login startup| codexLimitWatchRuntime
    codexLimitWatchRuntime -->|local notification| codexResetAlert
    codexLimitWatchRuntime -->|reset, timing, news and health| ntfyPushService
    ntfyPushService -->|pushes| codexResetAlert
    homeLinks -->|command| xBookmarksRuntime
    xBookmarkAccess -->|read-only OAuth and paid reads| xBookmarksRuntime
    githubTodoAccess -->|authenticated issue access| xBookmarksRuntime
    localTools -->|xurl and GitHub CLI| xBookmarksRuntime
    xBookmarksRuntime -->|creates only with apply| todoInbox
    xBookmarksRuntime -->|records returned issue URLs| xBookmarkReceipts
    homeLinks -->|manual shortlist command| todoShortlistRuntime
    githubTodoAccess -->|open issues read only| todoShortlistRuntime
    xPostPreviewAccess -->|public text only| todoShortlistRuntime
    todoShortlistRuntime -->|tool-free assessment; live proof pending| todoShortlistModel
    todoShortlistRuntime -->|successful assessments only| todoShortlistReceipts
    messagesHistory -->|read only after local approval| imessageTodoRuntime
    homeLinks -->|manual review command| imessageTodoRuntime
    githubTodoAccess -->|authenticated issue access| imessageTodoRuntime
    linearTodoAccess -->|scoped read and issue create| imessageTodoRuntime
    xPostPreviewAccess -->|optional public Post preview| imessageTodoRuntime
    localTools -->|fzf and optional GitHub CLI| imessageTodoRuntime
    imessageTodoRuntime -->|when selected, creates after confirmation| todoInbox
    imessageTodoRuntime -->|when selected, creates after confirmation| linearTodoInbox
    imessageTodoRuntime -->|records hashes and returned URLs| imessageTodoReceipts
    homeLinks -->|manual review command| issueWorkbenchRuntime
    engineeringIssueAccess -->|read-only issue and PR access| issueWorkbenchRuntime
    localTools -->|GitHub CLI, Git, and Codex| issueWorkbenchRuntime
    issueWorkbenchRuntime -.->|operator-confirmed interactive handoff; live unverified| issueWorkbenchHandoff
    homeLinks -->|manual loopback command| issueWorkbenchWebRuntime
    engineeringIssueAccess -->|allowlisted reads| issueWorkbenchWebRuntime
    localTools -->|Python, Git, and GitHub CLI| issueWorkbenchWebRuntime
    issueWorkbenchWebRuntime -->|caches and records locally| issueWorkbenchWebState
    issueWorkbenchWebRuntime -.->|confirmed packet handoff only| issueWorkbenchWebHandoff

    _docs_setup_md -->|manual sequence| stowRunner
    _docs_setup_md -->|manual restore| _scripts_brewfile_helpers
    _docs_setup_md -->|manual initialization| _scripts_local_config_py
    _scripts_local_config_py -->|seed or detach with backup| home_local_config
    _docs_setup_md -->|manual drift review| _scripts_local_config_drift_check_py
    home_local_config -->|reads settings| _scripts_local_config_drift_check_py
    home_local_config -->|native permissions and Bash hook| STOWED_agents_bash_guard_claude
    agentConfig -->|shared guard via Stow| STOWED_agents_bash_guard_claude

    classDef manual fill:#eef6ff,stroke:#0969da,color:#082f49;
    class _docs_hetzner_vps_agent_coding_plan_md,_docs_hetzner_vps_agent_coding_plan_md_browser manual;
    class _docs_setup_md,_scripts_local_config_py,_scripts_local_config_drift_check_py,bunGlobalInstaller,macosDefaults,keyboardLayout,vpsRunbook,_scripts_render_hetzner_vps_ts,macosDefaultsCli,via,vpsOperator,creditStatus,codexLimitWatchRuntime,codexResetAlert,xBookmarksRuntime,imessageTodoRuntime,issueWorkbenchRuntime,issueWorkbenchHandoff,issueWorkbenchWebRuntime,issueWorkbenchWebHandoff manual;
```

## Scope and evidence

Later lives in [sethkvam/later](https://github.com/sethkvam/later) and is outside
this repository's provisioning graph. See [the migration handoff](../later.md).

| Area                | Source of truth                                         | What the diagram claims                                                                                                                                            |
| ------------------- | ------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Home configuration  | `STOWED/**`, `_scripts/stowfile.sh`, `_scripts/link-agent-skills.py`, `_scripts/local-config.py`, `_templates/**` | GNU Stow links shared defaults, authored hooks, profiles, source, and the shell theme with real runtime directories. The skill helper exposes complete skill folders, backs up matching legacy link trees, and preserves local content. The local config helper seeds missing settings and detaches legacy config links with backups. |
| Local tools         | `homebrew/Brewfile`, mise config, JavaScript tool manifests, and `_scripts/bun-global-install.sh` | The Brewfile declares Homebrew packages plus persistent npm and uv tools; mise declares Bun and language runtimes; an exact Bun-global manifest has a manual restore script; the npm list is reference-only and the on-demand JavaScript list documents manual invocations. Brewfile helpers install without upgrades and promote only successful, parsed exports. None proves installation on a host. |
| Codex worktrees     | `.codex/environments/environment.toml`, `_scripts/check.py`, `_scripts/test-*.py`, `_scripts/test-bash-guard.sh` | New managed worktrees check prerequisites. Validate checks tracked AI-credit sources, submodule metadata, shell syntax/lint, guard fixtures, and all Dotfiles Python suites; skipped tests fail the aggregate check. Blender and host acceptance remain separate. |
| Blender MCP | `.gitmodules`, `blender_mcp` Git submodule | Git initializes the pinned private `sethkvam/blender_mcp` development copy, derived from Blender Lab upstream. Its locked Python environment and unit/integration checks are separate manual steps documented in `_docs/validation.md`. |
| AI credit estimate  | `STOWED/ai-credits/**`, `STOWED/tmux/.tmux.conf`        | Stow exposes a local metadata collector and tmux renderer; SwiftBar activation remains an explicit host choice.                                                    |
| Codex limit alert   | [`_docs/codex-limit-watch.md`](../codex-limit-watch.md), `STOWED/codex-limit-watch/**`, `_scripts/test-codex-limit-watch.py`, `_scripts/install-codex-limit-watch.py` | The dedicated installer copies a durable runtime and enables a user LaunchAgent at login, polling Codex and Claude every minute and official RSS hourly. Private ntfy configuration and account credentials remain local; fixture checks are separate from live account, reboot, and physical-iPhone proof. |
| X bookmark capture  | `STOWED/x-bookmarks/**`, `_scripts/test-x-bookmarks.py` | Stow exposes a manually invoked, read-only X importer; the Brewfile supplies xurl and GitHub CLI. Only `--apply` creates private GitHub issues and local receipts. |
| iMessage todo review | `STOWED/agents/.local/bin/imessage-todo`, `STOWED/agents/.local/share/imessage-todo/**`, `_scripts/test-imessage-todo-ingest.py` | Stow exposes a manual local reviewer. It reads only selected Messages conversations, may fetch a recognized public X Post preview from X oEmbed, and creates issues in either the configured private GitHub repository or one Linear team only after explicit confirmation; live Messages and destination access remain operator checks. |
| SQLite approved inbox | `STOWED/agents/.local/share/imessage-todo/{inbox,inbox_cli,app,promotion,migration}.py`, `schema.sql`, `requirements.lock`, `_scripts/test-imessage-todo-*.py` | Owns approved content and local receipts; exact-draft publication is separate. Manual setup generates login startup; Tailscale configuration, personal migration, and live devices remain operator checks. |
| Todo shortlist | `STOWED/agents/.local/bin/todo-shortlist`, `STOWED/agents/.local/share/imessage-todo/shortlist.py`, `_scripts/test-todo-shortlist.py` | Manual read-only review of active local items or legacy open todo issues. Only fetched canonical public X text goes to a tool-free model API request; local receipts store UUIDs or legacy issue IDs and dates. Live model quality remains unverified. |
| Issue workbench review | `STOWED/agents/.local/bin/issue-workbench-tui`, `STOWED/agents/.local/share/issue-workbench-tui/**`, `_scripts/test-issue-workbench-tui.py` | Stow exposes a manual GitHub issue/PR review TUI. A separate worktree and normal interactive Codex handoff require startup opt-in, typed confirmation, and fresh duplicate guards; live dispatch remains unverified. |
| Issue workbench web review | `STOWED/agents/.local/bin/issue-workbench-web`, `STOWED/agents/.local/share/issue-workbench-web/**`, `_scripts/test-issue-workbench-web.py` | Stow exposes a loopback-only reviewer backed by disposable private SQLite state. An opt-in confirmed handoff creates only an isolated worktree and prompt packet for a separate operator-controlled Codex task. |
| Skill catalog experiment | `_experiments/skill-catalog/**` | Manually run Bun imports designated skill roots into private ignored SQLite state. The loopback UI edits groups and agent/global/project profiles, previews changes, and explicitly applies local links and visibility settings with durable backups and Undo. Temporary-home apply/undo and browser checks cover the implementation; actual host adoption and fresh agent-session loading remain pending. |
| Host-specific setup | `macos/`, `keyboard/`, `_scripts/hetzner-vps/`          | These are separate, operator-invoked paths rather than one automatic installer.                                                                                    |
| VPS field guide | `_docs/hetzner-vps-agent-coding-plan.md`, `_docs/hetzner-vps-hardening-checklist.md`, `_scripts/render-hetzner-vps.ts`, `_docs/hetzner-vps.html` | Manual Bun Markdown rendering embeds both guides into one offline HTML file. `--check` verifies source freshness; browser checkmarks are personal local state. |
| VPS browser feedback | `_docs/hetzner-vps-agent-coding-plan.md`, `_docs/hetzner-vps-hardening-checklist.md`, `_docs/hetzner-vps-agent-coding-research.md` | Manual development guidance runs Codex, headless Chromium via Playwright CLI, and a loopback app as `coder`. The actual agent must inspect, interact, diagnose, fix, and verify the app. Installation, browser access, and live acceptance remain unverified; hardening scripts do not configure this workflow. |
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
