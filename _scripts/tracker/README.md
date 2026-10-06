# Tracker

A local browser view of the Local Markdown issue tracker in `.scratch/`
(see `docs/agents/issue-tracker.md`). It reads every
`.scratch/<feature>/issues/*.md` file on each request, so it always shows the
current files.

```sh
make tracker                        # serves http://127.0.0.1:8765/ and opens a new Safari window
make tracker TRACKER_BROWSER="Google Chrome"
go run -C _scripts/tracker . -addr 127.0.0.1:9000 -root ~/.dotfiles   # no browser
```

Stop the server with Ctrl-C. `-open Safari` makes a new window when Safari is
already running (macOS asks once to let your terminal control Safari) and
otherwise launches Safari with the page. Chromium browsers get `--new-window`.

The server finds `.scratch/` by searching upward from its working directory,
so it serves whichever checkout or worktree you run it from. Pass `-root` to
choose one explicitly.

## Actions

- **Apply now** edits the issue file immediately: set a triage role, close,
  close as wontfix, reopen, or add a comment. Each edit appends a dated entry
  under `## Comments`, with the optional note.
- **Queue for agent** (work on it, clarify with me, verify and close) builds one
  prompt to paste into Claude Code or Codex. These need an agent to do the work.

Edits are ordinary file changes; review and commit them with Git.

## Safety

The server listens on loopback only and refuses other addresses. It rejects
non-loopback `Host` headers and any write without the `X-Tracker-Request`
header, so other websites cannot post to it. It accepts only
`<feature>/issues/<file>.md` paths, and it refuses an edit when the file
changed on disk after the page loaded.

## Checks

`python3 _scripts/check.py` runs `go vet` and `go test` for this package.
