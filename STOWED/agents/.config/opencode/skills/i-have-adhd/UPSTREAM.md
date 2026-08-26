# Upstream provenance

- Repository: https://github.com/ayghri/i-have-adhd
- Revision: `cbe69fb83c08a37cf54d5ec9ec6bb88c8bc9973c`
- Installed paths: `skills/i-have-adhd` and `.opencode/command/i-have-adhd.md`
- License: MIT

The canonical skill is installed in OpenCode's native global skill directory
so GNU Stow owns the installation. Codex uses the same canonical skill through
a stowed link; the shared `~/.agents/skills` directory is intentionally not
used.

The upstream Claude-only `disable-model-invocation` frontmatter field is
omitted because OpenCode filters skills containing unsupported frontmatter.
Codex remains explicit-only through `agents/openai.yaml`.
