# 1. Install
brew install docker/tap/sbx

# 2. Authenticate with Docker Sandboxes
sbx login

# 3. Add your LLM provider key
sbx secret set -g openai
# or: sbx secret set -g anthropic

# 4. Run in a repo
cd ~/src/my-project
sbx run opencode

cd ~/src/my-existing-repo

# Keep sbx worktrees out of git status
echo '.sbx/' >> .gitignore

# Run OpenCode on an isolated branch/worktree
sbx run opencode --branch ai/opencode-task 
sbx run codex --branch ai/codex-task 
