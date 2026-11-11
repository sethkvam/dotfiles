# Homebrew quick reference

[`Brewfile`](Brewfile) is the tracked package inventory for this dotfiles
repository. It contains 58 declarations: 2 taps, 30 formulae, 8 casks, 15
Visual Studio Code extensions, 2 uv tools, and 1 global npm package.

This documents the repository's desired state, not a fresh scan of the current
machine. An item can be listed here even when it is not presently installed,
and locally installed items or transitive dependencies are out of scope unless
they are declared explicitly in the Brewfile.

Each item below links to its official project, vendor documentation, or package
listing. Descriptions are intentionally short so this stays useful as a quick
reference.

## Relationship map

Solid arrows show declared package, provider, runtime, or extension
relationships. Dotted arrows show common workflow relationships, not Homebrew
dependencies. The map highlights connected tools; standalone utilities remain
in the tables below. Extension relationships follow the official
[Python extension](https://marketplace.visualstudio.com/items?itemName=ms-python.python)
and [C/C++ Extension Pack](https://marketplace.visualstudio.com/items?itemName=ms-vscode.cpptools-extension-pack)
listings.

```mermaid
flowchart TD
    %% source[brewManifest]: homebrew/Brewfile
    brewManifest["homebrew/Brewfile"]
    taps["Taps"]
    formulae["Formulae"]
    casks["Casks"]
    vscodeExtensions["VS Code extensions"]
    uvTools["uv tools"]
    npmGlobals["Global npm packages"]

    brewManifest -->|declares| taps
    brewManifest -->|declares| formulae
    brewManifest -->|declares| casks
    brewManifest -->|declares| vscodeExtensions
    brewManifest -->|declares| uvTools
    brewManifest -->|declares| npmGlobals

    dockerTap["docker/tap"] -->|provides| sbx["sbx"]
    taps --> dockerTap
    casks --> sbx

    visualStudioCode["Visual Studio Code"] -->|hosts| vscodeExtensions
    casks --> visualStudioCode

    pythonExtension["Python"] -->|optionally installs| pythonAddons["Pylance<br/>Python Debugger<br/>Python Environments"]
    cppPack["C/C++ Extension Pack"] -->|bundles| cppAddons["C/C++<br/>C/C++ Themes<br/>C/C++ DevTools<br/>CMake Tools"]
    vscodeExtensions --> pythonExtension
    vscodeExtensions --> cppPack

    %% source[npmRuntime]: STOWED/npm/README.md
    mise["mise"] -->|manages outside Brewfile| nodeRuntime["Node.js runtime"]
    mise -->|manages outside Brewfile| bunRuntime["Bun runtime"]
    nodeRuntime -->|provides| npm["npm"]
    npm -->|installs| npmGlobals
    npmGlobals --> corepack["Corepack"]

    %% source[bunGlobals]: STOWED/npm/bun-global-packages.txt, _scripts/bun-global-install.sh
    bunRuntime -->|restores exact manifest| bunGlobals["Global Bun packages"]
    bunGlobals --> mmdc["Mermaid CLI / mmdc"]
    bunGlobals --> prettier["Prettier"]
    bunGlobals --> sfw["sfw"]
    bunGlobals --> typescript["TypeScript"]
    sfw -.->|wraps package installs| npm
    formulae --> mise

    uvRuntime["uv"] -->|installs| uvTools
    formulae --> uvRuntime

    batExtras["bat-extras"] -->|extends| bat["bat"]
    formulae --> batExtras
    formulae --> bat

    containerExtensions["Containers<br/>Dev Containers"] -.->|use a container engine| dockerCli["Docker CLI<br/>Rancher Desktop, outside Brewfile"]
    vscodeExtensions --> containerExtensions

    multiplexers["tmux / herdr"]
    multiplexers -.->|run| codex["Codex"]
    formulae --> multiplexers
    casks --> codex
```

## Taps

Taps add package repositories to Homebrew; they are sources for packages rather
than end-user tools themselves.

| Item                                                               | What it provides                                                |
| ------------------------------------------------------------------ | --------------------------------------------------------------- |
| [`docker/tap`](https://github.com/docker/homebrew-tap)             | Docker's Homebrew releases, used here for `sbx`.                |
| [`xdevplatform/tap`](https://github.com/xdevplatform/homebrew-tap) | The X developer platform's releases, used here for `xurl`.      |

## Formulae

Formulae are command-line tools and libraries installed by Homebrew.

| Item                                                                              | What it does                                                                           |
| --------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------- |
| [`bat`](https://github.com/sharkdp/bat)                                           | Displays files with syntax highlighting, Git integration, and paging.                  |
| [`bat-extras`](https://github.com/eth-p/bat-extras)                               | Adds helper scripts that integrate `bat` with tools such as `man`, `grep`, and `diff`. |
| [`coreutils`](https://www.gnu.org/software/coreutils/)                            | Provides GNU file, shell, and text-processing utilities.                               |
| [`emacs`](https://www.gnu.org/software/emacs/)                                    | Provides the GNU Emacs editor and command-line tools.                                  |
| [`entr`](https://eradman.com/entrproject/)                                        | Runs a command whenever watched files change.                                          |
| [`eza`](https://eza.rocks/)                                                       | Provides a modern, colorized replacement for `ls`.                                     |
| [`ffmpeg`](https://ffmpeg.org/)                                                  | Records, converts, and streams audio and video.                                        |
| [`fzf`](https://junegunn.github.io/fzf/)                                          | Adds an interactive command-line fuzzy finder.                                         |
| [`gdu`](https://github.com/dundee/gdu)                                            | Analyzes disk usage in an interactive terminal interface.                              |
| [`gh`](https://cli.github.com/)                                                   | Works with GitHub repositories, issues, pull requests, and Actions from the terminal.  |
| [`git-delta`](https://dandavison.github.io/delta/)                                | Renders readable, syntax-highlighted Git diffs.                                        |
| [`git-filter-repo`](https://github.com/newren/git-filter-repo)                    | Rewrites Git history quickly and safely.                                               |
| [`git-lfs`](https://git-lfs.com/)                                                 | Versions large files outside the main Git object store.                                |
| [`gum`](https://github.com/charmbracelet/gum)                                     | Draws the checklist and confirmation prompts used by `bupd`.                           |
| [`herdr`](https://herdr.dev/)                                                     | Multiplexes coding agents in terminal-based workflows.                                 |
| [`jq`](https://jqlang.github.io/jq/)                                              | Filters, transforms, and queries JSON from the command line.                           |
| [`mise`](https://mise.jdx.dev/)                                                   | Installs and selects project-specific language runtimes and tools.                     |
| [`ripgrep`](https://github.com/BurntSushi/ripgrep)                                | Searches text recursively with fast, Git-aware defaults.                               |
| [`pkgconf`](https://github.com/pkgconf/pkgconf)                                   | Resolves compiler and linker flags from package metadata.                              |
| [`powershell`](https://learn.microsoft.com/powershell/)                           | Provides Microsoft's cross-platform command shell and scripting language.              |
| [`rustup`](https://rust-lang.github.io/rustup/)                                   | Installs and switches Rust toolchains and targets.                                     |
| [`sdl2-compat`](https://github.com/libsdl-org/sdl2-compat)                        | Runs SDL2 software through an SDL3-backed compatibility layer.                         |
| [`sevenzip`](https://7-zip.org/)                                                  | Creates and extracts 7-Zip and other archive formats.                                  |
| [`stow`](https://www.gnu.org/software/stow/)                                      | Manages symlink trees, used here to deploy dotfiles into the home directory.           |
| [`tesseract`](https://github.com/tesseract-ocr/tesseract)                         | Recognizes text in images (OCR).                                                       |
| [`tmux`](https://tmux.github.io/)                                                 | Creates persistent terminal sessions with multiple windows and panes.                  |
| [`trash`](https://github.com/ali-rantakari/trash)                                 | Moves files and folders to the macOS Trash from the command line.                      |
| [`tree`](https://oldmanprogrammer.net/source.php?dir=projects/tree)               | Displays directory structures as indented trees.                                       |
| [`uv`](https://docs.astral.sh/uv/)                                               | Manages Python projects, environments, dependencies, and standalone CLI tools.          |
| [`zsh-syntax-highlighting`](https://github.com/zsh-users/zsh-syntax-highlighting) | Adds interactive syntax highlighting to Zsh.                                           |

## Casks

Casks install macOS applications and vendor-distributed command-line tools.

| Item                                                         | What it does                                                          |
| ------------------------------------------------------------ | --------------------------------------------------------------------- |
| [`1password-cli`](https://developer.1password.com/docs/cli/) | Accesses 1Password vault data and integrations from the command line. |
| [`codex`](https://learn.chatgpt.com/docs/codex/cli)          | Runs OpenAI's coding agent from the terminal.                         |
| [`docker/tap/sbx`](https://docs.docker.com/ai/sandboxes/)    | Runs AI coding agents in isolated microVM environments.               |
| [`fluidvoice`](https://formulae.brew.sh/cask/fluidvoice)     | Provides offline voice-to-text dictation.                             |
| [`libreoffice`](https://www.libreoffice.org/)                | Provides a free office suite for documents, sheets, and slides.       |
| [`t3-code`](https://formulae.brew.sh/cask/t3-code)           | Provides a desktop GUI for running coding agents.                     |
| [`visual-studio-code`](https://code.visualstudio.com/)       | Provides Microsoft's extensible source-code editor.                   |
| [`xdevplatform/tap/xurl`](https://github.com/xdevplatform/xurl) | Sends authenticated, curl-style requests to the X API.             |

## Visual Studio Code extensions

| Item                                                                                                                               | What it does                                                               |
| ---------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------- |
| [`github.vscode-github-actions`](https://marketplace.visualstudio.com/items?itemName=github.vscode-github-actions)                 | Authors workflows and manages GitHub Actions runs from VS Code.            |
| [`ms-azuretools.vscode-bicep`](https://marketplace.visualstudio.com/items?itemName=ms-azuretools.vscode-bicep)                     | Adds validation, IntelliSense, and other language tooling for Bicep.       |
| [`ms-azuretools.vscode-containers`](https://marketplace.visualstudio.com/items?itemName=ms-azuretools.vscode-containers)           | Builds, manages, deploys, and debugs containerized applications.           |
| [`ms-dotnettools.vscode-dotnet-runtime`](https://marketplace.visualstudio.com/items?itemName=ms-dotnettools.vscode-dotnet-runtime) | Installs .NET runtimes and SDKs needed by other extensions.                |
| [`ms-python.debugpy`](https://marketplace.visualstudio.com/items?itemName=ms-python.debugpy)                                       | Debugs Python with breakpoints, stepping, and variable inspection.         |
| [`ms-python.python`](https://marketplace.visualstudio.com/items?itemName=ms-python.python)                                         | Adds core Python editing, testing, debugging, and environment integration. |
| [`ms-python.vscode-pylance`](https://marketplace.visualstudio.com/items?itemName=ms-python.vscode-pylance)                         | Provides fast, type-aware Python language support and IntelliSense.        |
| [`ms-python.vscode-python-envs`](https://marketplace.visualstudio.com/items?itemName=ms-python.vscode-python-envs)                 | Creates, selects, and manages Python environments and packages.            |
| [`ms-vscode-remote.remote-containers`](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-containers)     | Uses a container as a reproducible, full-featured development environment. |
| [`ms-vscode.cmake-tools`](https://marketplace.visualstudio.com/items?itemName=ms-vscode.cmake-tools)                               | Configures, builds, tests, and debugs CMake projects.                      |
| [`ms-vscode.cpp-devtools`](https://marketplace.visualstudio.com/items?itemName=ms-vscode.cpp-devtools)                             | Exposes C++ and CMake-aware tools to GitHub Copilot agent mode.            |
| [`ms-vscode.cpptools`](https://marketplace.visualstudio.com/items?itemName=ms-vscode.cpptools)                                     | Adds C and C++ IntelliSense, code navigation, and debugging.               |
| [`ms-vscode.cpptools-extension-pack`](https://marketplace.visualstudio.com/items?itemName=ms-vscode.cpptools-extension-pack)       | Bundles Microsoft's core C/C++ and CMake extensions.                       |
| [`ms-vscode.cpptools-themes`](https://marketplace.visualstudio.com/items?itemName=ms-vscode.cpptools-themes)                       | Adds Visual Studio-inspired themes with C/C++ semantic coloring.           |
| [`ms-vscode.makefile-tools`](https://marketplace.visualstudio.com/items?itemName=ms-vscode.makefile-tools)                         | Configures and builds Makefile projects with VS Code integration.          |

## uv tools

These Python CLI tools are installed through the Brewfile's `uv` stanza.

| Item                                                                 | What it does                                                         |
| -------------------------------------------------------------------- | -------------------------------------------------------------------- |
| [`blender-mcp-server`](https://github.com/djeada/blender-mcp-server) | Exposes Blender operations through MCP for agent-assisted workflows. |
| [`ipython`](https://ipython.org/)                                   | Provides an enhanced interactive Python shell for cross-project use.  |

Project linters and formatters such as Ruff and Black belong in each project's
`pyproject.toml` and lockfile. Use `uvx` for an occasional unpinned run instead
of adding another global tool entry. `prek`, pinned in the mise config with
the other validation tools, is the global pre-commit hook runner.

## Global npm packages

These packages are installed globally by `brew bundle`, not managed by a
project's local `package.json`.

| Item                                             | What it does                                                                    |
| ------------------------------------------------ | ------------------------------------------------------------------------------- |
| [`corepack`](https://github.com/nodejs/corepack) | Selects and launches the package-manager version declared by a Node.js project. |

## Global Bun packages

These packages are outside the Brewfile declaration count. Their exact direct
versions and reviewed lifecycle-script trust are recorded in
`STOWED/npm/bun-global-packages.txt` and restored manually with
`bash _scripts/bun-global-install.sh`.

| Item                                                                       | What it does                                                              |
| -------------------------------------------------------------------------- | ------------------------------------------------------------------------- |
| [`@mermaid-js/mermaid-cli`](https://github.com/mermaid-js/mermaid-cli)      | Provides `mmdc` for validating and rendering Mermaid diagrams.           |
| [`prettier`](https://prettier.io/)                                         | Formats source code consistently across supported languages.             |
| [`sfw`](https://github.com/SocketDev/sfw-installer)                        | Wraps npm with Socket Firewall package-safety checks.                    |
| [`typescript`](https://www.typescriptlang.org/)                            | Provides the TypeScript compiler and language tooling.                   |
