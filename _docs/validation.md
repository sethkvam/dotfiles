# Repository validation

Run the same command as the Codex **Validate** action:

```bash
python3 -B _scripts/check.py
```

It needs Git, Bash, Python 3.11+, jq, ShellCheck, GNU Stow, and Go. It checks:

- the AI-credit launcher, implementation, and SwiftBar source are tracked and present;
- submodule metadata is readable, without fetching or initializing the submodule;
- Bash syntax for `_scripts/**/*.sh` and the maintained shell entry points;
- ShellCheck for `bupd`, the Stow and Brewfile helpers, guard/harness, and AI-credit shell entry points;
- `go vet` and `go test` for the tracker server in `_scripts/tracker`;
- the guard fixtures and every maintained `_scripts/test-*.py` suite, including local tools
  and temporary-target Stow, local configuration migration, and Brewfile failure tests;
- the context stack fixtures (`_scripts/context-stack/test_context_stack.py`), which build a
  synthetic home, repository, Codex rollout, and Claude transcript in a temporary directory.

The archived [iMessage Todo project](zzzz_Archive/imessage-todo/README.md) and
[issue workbench](zzzz_Archive/issue-workbench/README.md), and
[X-bookmarks](zzzz_Archive/x-bookmarks/README.md), including their optional
web runtimes and test suites, are outside this validation command.

Configuration fixtures verify that tracked settings remain linked through
Stow and helper reruns, while untracked overrides retain their contents. Credit fixtures cover repeated token snapshots,
changed default tiers, missing sources, database paths with URI characters,
and repeated or delayed calibration acceptance.

The check does not install packages, apply Stow to the home directory, read
personal Messages or usage history, or contact issue trackers. Test state lives
in temporary directories. The HTTP tests bind loopback; any skipped test fails
the aggregate command so a sandbox-restricted run cannot look complete.

For newly added source files, add the intended files to Git before running the
source-completeness check. Review the diff and keep private state out of Git.

## Blender MCP

The submodule URL and pinned revision are recorded in `.gitmodules` and the
parent Git index. A fresh checkout can retrieve it with:

```bash
git submodule update --init blender_mcp
```

The submodule uses the private `sethkvam/blender_mcp` development copy so its
compatibility and validation fixes are available to fresh checkouts. GitHub
access to that repository is required. Its upstream source remains
<https://projects.blender.org/lab/blender_mcp.git>.

Blender has a separate Python environment and validation path. From its `mcp`
directory, restore dependencies using the tracked `uv.lock`:

```bash
uv sync --locked
```

Then, from the `blender_mcp` root:

```bash
make test_unit PYTHON=mcp/.venv/bin/python
make check_mypy PYTHON=mcp/.venv/bin/python
```

The unit target does not start Blender or an LLM. Type checking preserves the
checker's exit status, including a missing checker. MCP remains on its compatible
v1 major version; update the lockfile deliberately when changing dependencies.
`make test` additionally starts the Blender integration suite and remains a
separate operator-run check.

Changes inside `blender_mcp` must be reviewed and committed in that repository
before the parent can record their new commit. A `.gitmodules` mapping alone
does not publish uncommitted submodule changes.

## Architecture and host acceptance

When changing the architecture overview, also run:

```bash
bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md
```

Rendering requires the separately installed Mermaid CLI and a browser. Actual
GitHub writes, notifications, macOS setup, and remote
VPS operations are separate acceptance steps, not effects of validation.
