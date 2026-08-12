---------------------
Strategy
---------------------
GitHub repo
   ↓ clone
~/.dotfiles
   ↓ stow
~/.zshrc, ~/.gitconfig, ~/.config/nvim, etc.
   ↓ brew bundle
Homebrew formulae, casks, taps

---------------------
New Machine Setup - untested
---------------------
echo "Installing Command Line Tools (CLT) for Xcode..."
xcode-select --install

git clone https://github.com/YOUR_USERNAME/dotfiles.git ~/dotfiles
cd ~/dotfiles

./install.sh

---------------------
Python
---------------------
mise manages global/default Python versions.
uv manages Python project environments, dependencies, and lockfiles.
The Brewfile declares persistent Python CLI tools; use uvx for one-off tools
and keep project linters and formatters in each project's lockfile.

---------------------
Tooling/Versioning Strategy
---------------------
Use mise for Node/Python/Go.
Use rustup for Rust.
Use uv for Python projects and Python CLI tools.
Use sfw to intercept package safety.

---------------------
Operational guides
---------------------
- [local AI credit tracker](ai-credit-tracker.md)
- [Codex plugins and computer access](codex-plugins.md)
- [iMessage todo ingestion](imessage-todo-ingestion.md)
- [iMessage todo ingestion design](imessage-todo-ingestion-plan.md)
- [X bookmarks to todos and read later](x-bookmark-todos.md)

---------------------
Future thoughts
---------------------
- durable todo workflow: [todo-workflow.md](todo-workflow.md)
- more hooks: https://agentpatterns.ai/verification/hooks-vs-prompts/#what-hooks-can-enforce
- starship (zsh)
- more macos default scripts
- actually testing the scripting pipes
- vscode (complex actually, reeval exact steps) (or use built in Settings Sync)
    - vscode settings.json, keybindings.json, snippets/*
    - vscode extensions:
            backup:
                    mkdir -p ~/dotfiles/vscode/.config/vscode
                    code --list-extensions | sort > ~/dotfiles/vscode/.config/vscode/extensions.txt

            reinstall:
                    echo "Installing VS Code extensions..."

                    if command -v code >/dev/null 2>&1; then
                    while read -r extension; do
                        [[ -z "$extension" ]] && continue
                        code --install-extension "$extension"
                    done < "$DOTFILES_DIR/vscode/.config/vscode/extensions.txt"
                    else
                    echo "VS Code CLI 'code' not found. Open VS Code and install the shell command, then rerun this step."
                    fi




---------------------
Placeholder
---------------------
