@~/.agents/AGENTS.md

## Claude-specific instructions

### gh
`gh` leaves the sandbox only as a bare call: shape its output with `--jq`, `--limit` and `-R owner/repo`, not pipes, `cd` or `$(…)`.

### Heredocs

Keep `cd` and heredocs in separate Bash calls: the guard blocks the combination because Claude Code stalls on it. Write scripts with the Write tool and run them by absolute path.

### Subagent fan-out

You may fan work out to Haiku subagents on your own judgment, without asking first,
when the work splits into independent pieces and each result can be checked quickly
and objectively (broad searches, long log triage, variants against fast tests, parallel
bug hypotheses). Plan, choose, and verify results yourself; keep edits, review, and
judgment calls on the main model. Don't parallelize checks that share build output or
a single host. Say when you fanned out and how many workers ran.

### Clarifying questions

The "non-interactive" MCP notice only concerns OAuth; ask clarifying questions with AskUserQuestion when a decision is genuinely mine.
