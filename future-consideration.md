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
