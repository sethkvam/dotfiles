# Issue workbench terminal operation

Archived on 2026-10-03. See the [archive index](../../README.md) for scope
and historical command paths.

This guide documents an optional GitHub review tool. It applies when the user
explicitly chooses the tool; it does not select a repository issue tracker or
establish agent capture rules.

`issue-workbench-tui` is a small, local, standard-library review surface for
GitHub Issues in `sethkvam/dotfiles`. GitHub remains the source of truth. The
program stores only an optional disposable JSON display snapshot in
`$XDG_CACHE_HOME/issue-workbench-tui/snapshot.json`; it has no database, queue,
or independent issue lifecycle.

## Install and review

The executable is stowed from
`STOWED/agents/.local/bin/issue-workbench-tui`. It resolves its sibling module
itself, so it is also runnable from a checkout before Stow is active:

```bash
STOWED/agents/.local/bin/issue-workbench-tui --inspect \
  --fixture STOWED/agents/.local/share/issue-workbench-tui/fixture.json
issue-workbench-tui
issue-workbench-tui --refresh
```

The first command is an offline, non-curses smoke: it prints the fixture issue
and PR URLs plus the generated untrusted-data prompt preview. The normal
command is review-only by default. It reads open issue bodies, comments,
labels, URLs, open PR bodies, and matching remote/local branch names using
argument-array `gh` and `git` calls. It never creates, labels, comments on,
closes, assigns, or otherwise changes an issue.

The terminal view has queue, body, comments, and metadata panes. `j`/`k` (and
arrows) select, `Tab` changes pane, `r` refreshes, `o` and `p` require `open`
before opening a validated GitHub issue/PR URL, `y` copies a validated URL when
the platform clipboard is available, `d` previews a handoff, and `q` exits.
Only `https://github.com/sethkvam/dotfiles/issues/<number>` and matching
`pull/<number>` URLs without query/fragment are accepted.

## Dispatch stop/go gate

Dispatch is deliberately serial and disabled unless the operator starts with:

```bash
issue-workbench-tui --enable-dispatch
```

The `D` key then requires the exact text `dispatch #N`. Immediately after that
confirmation, the application re-fetches the selected issue and open PR/branch
index. It stops before a worktree if any of these checks fail:

- the issue is not open or no longer has exactly the single canonical state
  `ready-for-agent`;
- query evidence is stale, malformed, or unavailable;
- an open PR body has a closing reference to the issue;
- `codex/issue-N-*` already exists locally or at `origin`; or
- the issue URL fails strict repository validation.

On go, it creates one separate worktree under
`$XDG_STATE_HOME/issue-workbench-tui/worktrees/issue-N-slug` on the deterministic
branch `codex/issue-N-slug`. It then runs the normal interactive command:

```text
codex --profile deep --cd <isolated-worktree> <generated-prompt>
```

The [deep model profile](../../../../../docs/agents/model-profiles.md) pins Sol/XHigh for this
unattended-to-interactive engineering boundary. The generated prompt invokes
`$lead-dev-orchestrator`, limits work to one issue, asks it to validate,
commit, push, and create a draft PR with `Closes #N`, and forbids auto-merge.
The normal interactive Codex session keeps its own approval prompts. This
implementation intentionally does **not** use `codex exec`, auto-approval,
bypass flags, `danger-full-access`, or autonomous publisher behavior. The
operator must approve any later Git/GitHub effects in that interactive session.

If the interactive launch fails after worktree creation, the worktree is
retained and its path is reported. Inspect it, continue it manually, or remove
that known worktree explicitly after inspection. The tool never auto-cleans or
reuses a retained worktree. The post-launch check succeeds only when a linked
PR is a draft and its head branch exactly matches the deterministic issue
branch; absent, non-draft, or wrong-branch PR evidence reports an unmet
postcondition while retaining the worktree. It never merges a PR.

## Security and privacy boundary

Issue titles, bodies, and comments are untrusted remote data. They are shown
as plain terminal text and labelled as untrusted in the prompt; they never form
shell syntax, a branch name (only a normalized ASCII title slug does), or a
URL. All subprocess commands use arrays with `shell=False`. The prompt limits
embedded body/comment data to 64 KiB and directs the lead to fetch the complete
canonical issue if needed. The tool uses existing `gh` authentication without
reading, saving, logging, or forwarding a token. Cache deletion is safe and
only causes a later re-fetch.

## Validation and current evidence

Run from the repository root:

```bash
python3 -B _scripts/test-issue-workbench-tui.py
PYTHONPYCACHEPREFIX=/private/tmp/issue-workbench-pyc python3 -m py_compile \
  STOWED/agents/.local/share/issue-workbench-tui/workbench.py
STOWED/agents/.local/bin/issue-workbench-tui --inspect \
  --fixture STOWED/agents/.local/share/issue-workbench-tui/fixture.json
python3 -B _scripts/test-x-bookmarks.py
bash _scripts/test-bash-guard.sh
bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md
git diff --check
```

The unit suite fakes `gh`, `git`, and `codex`; it makes no network call,
worktree, browser, clipboard, Codex launch, GitHub write, push, PR, or merge.
It verifies canonical labels, strict URLs, cache behavior, prompt/slug branch
construction, duplicate guards, disabled dispatch, fresh-preflight failure,
and the normal interactive command boundary. Live GitHub review, browser and
clipboard paths, an actual worktree launch, and an operator-approved draft PR
remain manual, environment-dependent checks.
