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

        %% source[codexLimitWatchPackage]: STOWED/codex-limit-watch/**, _scripts/test-codex-limit-watch.py, _docs/codex-limit-watch.md
        codexLimitWatchPackage["Codex weekly-limit watcher"]

        %% source[xBookmarksPackage]: STOWED/x-bookmarks/**, _scripts/test-x-bookmarks.py
        xBookmarksPackage["X bookmark importer package"]

        %% source[imessageTodoImporter]: STOWED/agents/.local/bin/imessage-todo, STOWED/agents/.local/share/imessage-todo/**, _scripts/test-imessage-todo-ingest.py
        imessageTodoImporter["Selective iMessage todo importer"]

        %% source[issueWorkbenchTui]: STOWED/agents/.local/bin/issue-workbench-tui, STOWED/agents/.local/share/issue-workbench-tui/**, _scripts/test-issue-workbench-tui.py
        issueWorkbenchTui["Review-first issue workbench TUI"]

        %% source[issueWorkbenchWeb]: STOWED/agents/.local/bin/issue-workbench-web, STOWED/agents/.local/share/issue-workbench-web/**, _scripts/test-issue-workbench-web.py
        issueWorkbenchWeb["Loopback issue workbench"]

        %% source[stowRunner]: _scripts/stowfile.sh
        stowRunner["_scripts/stowfile.sh"]

        %% source[brewManifest]: homebrew/Brewfile
        brewManifest["homebrew/Brewfile"]

        %% source[toolManifests]: STOWED/mise/.config/mise/config.toml, STOWED/npm/global-packages.txt, STOWED/npm/bun-global-packages.txt, STOWED/npm/bunx-packages.txt
        toolManifests["Runtime and JavaScript tool manifests"]

        %% source[bunGlobalInstaller]: _scripts/bun-global-install.sh, STOWED/npm/bun-global-packages.txt
        bunGlobalInstaller["Bun global CLI restore"]

        %% source[codexEnvironment]: .codex/environments/environment.toml
        codexEnvironment["Codex worktree environment"]

        %% source[macosDefaults]: macos/macos.sh
        macosDefaults["macos/macos.sh"]

        %% source[keyboardLayout]: keyboard/iris-rev-4/iris_rev__4.layout.json
        keyboardLayout["Iris keyboard layout"]

        %% source[vpsRunbook]: _scripts/hetzner-vps/**, _docs/hetzner-vps-hardening-checklist.md
        vpsRunbook["Hetzner VPS scripts and runbook"]

        %% source[draftInstaller]: _scripts/install-UNTESTED.sh
        draftInstaller["install-UNTESTED.sh"]
    end

    repository --> tracked

    subgraph runtimeInputs["Runtime inputs not managed by this repository"]
        direction TB
        nativeUsageMetadata["Codex and OpenCode local metadata"]
        codexAccountMeter["Authenticated Codex account meter"]
        ntfyPushService["ntfy.sh and iPhone subscription"]
        xBookmarkAccess["X OAuth app, credits, and bookmarks"]
        messagesHistory["Selected local Messages history"]
        githubTodoAccess["GitHub CLI auth and private todo repository"]
        %% source[linearTodoAccess]: STOWED/agents/.local/share/imessage-todo/ingest.py, _docs/imessage-todo-ingestion.md
        linearTodoAccess["Team-scoped Linear API key and personal team"]
        %% source[xPostPreviewAccess]: STOWED/agents/.local/share/imessage-todo/ingest.py, _docs/imessage-todo-ingestion.md
        xPostPreviewAccess["Public X oEmbed endpoint"]
        engineeringIssueAccess["GitHub CLI auth and dotfiles engineering tracker"]
    end

    subgraph consumers["Provisioning and validation tools"]
        direction TB
        gnuStow["GNU Stow"]
        packageManagers["Homebrew, mise, Bun, npm, bunx, and uv"]
        codexWorktree["Codex managed worktree"]
        macosDefaultsCli["macOS defaults CLI"]
        via["VIA keyboard configurator"]
        vpsOperator["Guarded operator workflow"]
        aiCreditsRuntime["Python and SQLite credit estimator"]
        codexLimitWatchRuntime["Codex app server and Python watcher"]
        xBookmarksRuntime["Python importer, xurl, and GitHub CLI"]
        imessageTodoRuntime["Python, SQLite, fzf, and selected issue client"]
        issueWorkbenchRuntime["Python curses, GitHub CLI, Git, and interactive Codex"]
        issueWorkbenchWebRuntime["Loopback Python, SQLite, Git, and GitHub CLI"]
    end

    stowRunner -->|selects packages| stowedPackages
    stowRunner -->|selects package| aiCreditsPackage
    stowRunner -->|selects package| codexLimitWatchPackage
    stowRunner -->|selects package| xBookmarksPackage
    stowedPackages -->|input| gnuStow
    aiCreditsPackage -->|input| gnuStow
    codexLimitWatchPackage -->|input| gnuStow
    xBookmarksPackage -->|input| gnuStow
    imessageTodoImporter -->|input| gnuStow
    issueWorkbenchTui -->|input| gnuStow
    issueWorkbenchWeb -->|input| gnuStow
    brewManifest -->|manifest| packageManagers
    toolManifests -.->|manual or unfinished path| packageManagers
    bunGlobalInstaller -->|manual exact restore| packageManagers
    codexEnvironment -->|setup and actions| codexWorktree
    macosDefaults -->|manual script| macosDefaultsCli
    keyboardLayout -->|manual import| via
    vpsRunbook -->|dry run, then apply| vpsOperator

    subgraph targets["Managed targets"]
        direction TB
        homeLinks["Home-directory symlinks"]
        agentConfig["Codex, OpenCode, skills, hooks, and Bash guard"]
        shellConfig["Shell, Git, SSH, tmux, editor, and runtime config"]
        localTools["Local applications and CLI tools"]
        worktreeChecks["Read-only prerequisites and Bash guard validation"]
        macosHost["macOS user defaults"]
        keyboardFirmware["Keyboard layout state"]
        remoteVps["Remote Ubuntu VPS"]
        usageLedger["Metadata-only usage ledger"]
        creditStatus["tmux and optional SwiftBar status"]
        codexResetAlert["One-minute Mac and iPhone reset alerts"]
        todoInbox["Private GitHub todo issues"]
        %% source[linearTodoInbox]: STOWED/agents/.local/share/imessage-todo/ingest.py, _docs/imessage-todo-ingestion.md
        linearTodoInbox["Personal Linear todo issues"]
        xBookmarkReceipts["Local bookmark ID receipts"]
        imessageTodoReceipts["Local hashed decisions and issue receipts"]
        %% source[issueWorkbenchHandoff]: STOWED/agents/.local/share/issue-workbench-tui/workbench.py, docs/agents/issue-workbench-tui.md
        issueWorkbenchHandoff["Isolated issue worktree and draft-PR handoff"]
        %% source[issueWorkbenchWebState]: STOWED/agents/.local/share/issue-workbench-web/app.py, docs/agents/issue-workbench-web-sqlite.md
        issueWorkbenchWebState["Private disposable issue cache and handoff packets"]
        %% source[issueWorkbenchWebHandoff]: STOWED/agents/.local/share/issue-workbench-web/app.py, docs/agents/issue-workbench-web-sqlite.md
        issueWorkbenchWebHandoff["Operator-reviewed isolated issue worktrees"]
    end

    gnuStow -->|creates or refreshes| homeLinks
    homeLinks --> agentConfig
    homeLinks --> shellConfig
    packageManagers -->|installs or updates| localTools
    codexWorktree -->|runs| worktreeChecks
    macosDefaultsCli -->|writes| macosHost
    via -->|applies| keyboardFirmware
    vpsOperator -->|applies with stop/go gates| remoteVps
    nativeUsageMetadata -->|read only| aiCreditsRuntime
    homeLinks -->|command and rates| aiCreditsRuntime
    aiCreditsRuntime -->|writes locally| usageLedger
    aiCreditsRuntime -->|renders estimate| creditStatus
    codexAccountMeter -->|read only| codexLimitWatchRuntime
    homeLinks -->|command and LaunchAgent| codexLimitWatchRuntime
    codexLimitWatchRuntime -->|local notification| codexResetAlert
    codexLimitWatchRuntime -->|publishes reset only| ntfyPushService
    ntfyPushService -->|pushes| codexResetAlert
    homeLinks -->|command| xBookmarksRuntime
    xBookmarkAccess -->|read-only OAuth and paid reads| xBookmarksRuntime
    githubTodoAccess -->|authenticated issue access| xBookmarksRuntime
    localTools -->|xurl and GitHub CLI| xBookmarksRuntime
    xBookmarksRuntime -->|creates only with apply| todoInbox
    xBookmarksRuntime -->|records returned issue URLs| xBookmarkReceipts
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

    draftInstaller -.->|unfinished orchestration| stowRunner
    draftInstaller -.->|unfinished orchestration| packageManagers

    classDef draft fill:#fff4cc,stroke:#9a6700,stroke-dasharray: 5 5,color:#3d2b00;
    classDef manual fill:#eef6ff,stroke:#0969da,color:#082f49;
    class draftInstaller draft;
    class bunGlobalInstaller,macosDefaults,keyboardLayout,vpsRunbook,macosDefaultsCli,via,vpsOperator,creditStatus,codexLimitWatchRuntime,codexResetAlert,xBookmarksRuntime,imessageTodoRuntime,issueWorkbenchRuntime,issueWorkbenchHandoff,issueWorkbenchWebRuntime,issueWorkbenchWebHandoff manual;
```

## Scope and evidence

| Area                | Source of truth                                         | What the diagram claims                                                                                                                                            |
| ------------------- | ------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Home configuration  | `STOWED/**`, `_scripts/stowfile.sh`                     | GNU Stow maps selected packages into the user's home directory.                                                                                                    |
| Local tools         | `homebrew/Brewfile`, mise config, JavaScript tool manifests, and `_scripts/bun-global-install.sh` | The Brewfile declares Homebrew packages plus persistent npm and uv tools; mise declares Bun and language runtimes; an exact Bun-global manifest has a manual restore script; separate npm and on-demand JavaScript lists feed manual or unfinished paths. None proves installation on a host. |
| Codex worktrees     | `.codex/environments/environment.toml`                  | New managed worktrees run read-only prerequisite checks and expose validation actions.                                                                             |
| AI credit estimate  | `STOWED/ai-credits/**`, `STOWED/tmux/.tmux.conf`        | Stow exposes a local metadata collector and tmux renderer; SwiftBar activation remains an explicit host choice.                                                    |
| Codex limit alert   | [`_docs/codex-limit-watch.md`](../codex-limit-watch.md), `STOWED/codex-limit-watch/**`, `_scripts/test-codex-limit-watch.py` | Stow exposes a one-shot account-meter probe and a one-minute LaunchAgent; macOS activation and the optional private ntfy topic remain explicit per-host actions.     |
| X bookmark capture  | `STOWED/x-bookmarks/**`, `_scripts/test-x-bookmarks.py` | Stow exposes a manually invoked, read-only X importer; the Brewfile supplies xurl and GitHub CLI. Only `--apply` creates private GitHub issues and local receipts. |
| iMessage todo review | `STOWED/agents/.local/bin/imessage-todo`, `STOWED/agents/.local/share/imessage-todo/**`, `_scripts/test-imessage-todo-ingest.py` | Stow exposes a manual local reviewer. It reads only selected Messages conversations, may fetch a recognized public X Post preview from X oEmbed, and creates issues in either the configured private GitHub repository or one Linear team only after explicit confirmation; live Messages and destination access remain operator checks. |
| Issue workbench review | `STOWED/agents/.local/bin/issue-workbench-tui`, `STOWED/agents/.local/share/issue-workbench-tui/**`, `_scripts/test-issue-workbench-tui.py` | Stow exposes a manual GitHub issue/PR review TUI. A separate worktree and normal interactive Codex handoff require startup opt-in, typed confirmation, and fresh duplicate guards; live dispatch remains unverified. |
| Issue workbench web review | `STOWED/agents/.local/bin/issue-workbench-web`, `STOWED/agents/.local/share/issue-workbench-web/**`, `_scripts/test-issue-workbench-web.py` | Stow exposes a loopback-only reviewer backed by disposable private SQLite state. An opt-in confirmed handoff creates only an isolated worktree and prompt packet for a separate operator-controlled Codex task. |
| Host-specific setup | `macos/`, `keyboard/`, `_scripts/hetzner-vps/`          | These are separate, operator-invoked paths rather than one automatic installer.                                                                                    |
| Draft orchestration | `_scripts/install-UNTESTED.sh`                          | The script intends to connect setup steps but remains explicitly unfinished and unverified.                                                                        |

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
