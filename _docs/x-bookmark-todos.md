# X Bookmarks to Todos and Read Later

`x-bookmarks` turns recent X bookmarks into durable issues in the private
[`sethkvam/todo`](https://github.com/sethkvam/todo) repository:

- **read later** creates an `explore` issue;
- **todo** creates an `inbox` issue;
- interactive runs can choose either mode or skip each bookmark.

The importer is deliberately one-way. It never deletes X bookmarks, closes
issues, or schedules itself. X's official
[`xurl`](https://docs.x.com/tools/xurl) CLI owns OAuth and token refresh; this
repository stores no X credentials. The importer keeps only the authenticated
X user ID, X post IDs, and successful GitHub issue receipts in its local files.
Post text is shown during review and used for a short issue title, but it is not
copied into the issue body or local state as an archival copy.

## One-Time Setup

### 1. Install the runtime and tracked command

`homebrew/Brewfile` includes the official `xurl` cask. Install it directly if
the rest of the Brewfile is already satisfied:

```bash
brew install --cask xdevplatform/tap/xurl
```

From the dotfiles checkout:

```bash
cd STOWED
stow --target="$HOME" --verbose x-bookmarks
```

This links `x-bookmarks` into `~/.local/bin` and its Python implementation into
`~/.local/lib`. It expects Python 3.11 or newer plus `xurl` and `gh`.

### 2. Check GitHub access

The destination repository and its `inbox` and `explore` labels already exist.
Verify the local GitHub CLI can reach it:

```bash
gh auth status
gh repo view sethkvam/todo
```

The importer checks GitHub before making a paid X bookmark read on an apply
run. A dry run does not contact GitHub.

### 3. Create and authorize a dedicated X app

In the [X Developer Console](https://console.x.com):

1. Create or select a project and app, then move it to the **Pay-per-use**
   package and **Production** environment.
2. Enable OAuth 2.0. Use the most restrictive read permission the console
   offers for this dedicated app.
3. Register this exact callback URL:

   ```text
   http://localhost:8080/callback
   ```

4. Purchase only the X API credits you are comfortable using and set a small
   spending limit. Auto-recharge is unnecessary for this manual workflow.
5. Copy the OAuth 2.0 Client ID and Client Secret.

Keep the Client Secret out of Codex, chat, and tracked files. In a local
Terminal, register and authorize it with xurl. The prompts below keep the
secret out of shell history:

```bash
read "CLIENT_ID?X Client ID: "
read -s "CLIENT_SECRET?X Client Secret: "
printf '\n'
xurl auth apps add x-bookmarks \
  --client-id "$CLIENT_ID" \
  --client-secret "$CLIENT_SECRET" \
  --redirect-uri http://localhost:8080/callback
unset CLIENT_ID CLIENT_SECRET
xurl auth oauth2 --app x-bookmarks
xurl auth default x-bookmarks
```

`xurl` stores app credentials and OAuth tokens in its private local
`~/.xurl/auth.yml`. Never add that directory to dotfiles or expose its contents
to an agent. The importer invokes only authenticated `GET` requests and never
uses xurl's write commands. xurl's OAuth consent controls the actual granted
scopes, so review that screen and stop if it grants more access than you accept.

The official X endpoint is
[`GET /2/users/{id}/bookmarks`](https://docs.x.com/x-api/users/get-bookmarks).
It requires user-context OAuth with `bookmark.read`, `tweet.read`, and
`users.read`. xurl manages the resulting access and refresh tokens.

### 4. Authorize and verify

```bash
x-bookmarks configure
x-bookmarks doctor
```

`configure` makes one authenticated `/2/users/me` request through xurl and
caches only the returned user ID and username in
`~/.config/x-bookmarks/config.json` with mode `0600`.

`doctor` checks Python, xurl's authentication status, GitHub CLI, the local X
user configuration, and access to the private todo repository. It performs no
X API reads.

## Daily Use

Start with a dry run:

```bash
x-bookmarks pull
```

The default run scans at most 100 recent bookmarks and shows at most 20 that
have not already been captured. To classify each one:

```bash
x-bookmarks pull --apply --interactive
```

At each bookmark, choose `r` for read later, `t` for todo, `s` to skip for this
run, or `q` to stop. The default choice is read later.

For a uniform non-interactive batch:

```bash
x-bookmarks pull --apply --mode read-later
x-bookmarks pull --apply --mode todo
```

To work farther back through an older backlog, increase the scan window while
keeping the write batch small:

```bash
x-bookmarks pull --scan-limit 500 --max-new 20
x-bookmarks pull --apply --interactive --scan-limit 500 --max-new 20
```

The scan limit is capped at 1,000. Increase it deliberately: X charges for the
resources returned even on a dry run.

## Cost Boundary

As of 2026-08-06, X documents **Owned Reads** of your own bookmarks at
**$0.001 per returned resource**, or $1 per 1,000 bookmarks. The default scan
therefore has a maximum listed bookmark-read cost of about **$0.10**. The
command prints an estimate based on the number of bookmarks returned. X says
prices may change, so verify the
[current X API pricing](https://docs.x.com/x-api/getting-started/pricing) before
a large initial import.

Authorization also reads the authenticated X user once. Its billing, if any,
is controlled by the current X Developer Console pricing rather than this
script. GitHub issue creation has no cost control in this tool.

## Idempotency and Local State

State lives at `~/.local/state/x-bookmarks/state.json` with mode `0600`. A
receipt is written only after `gh issue create` returns an issue URL. Each issue
also carries an `X-Bookmark-ID` marker. Before an apply run, the importer scans
up to 1,000 existing issues, reconciles those markers into local state, and
skips them. This makes a retry safe after interruption and usually prevents a
second Mac or a deleted local state file from recreating the same issue.

Dry runs rely only on local receipts because they intentionally avoid GitHub.
They may therefore preview an already-created issue if the local state file was
lost; the next apply run reconciles it before writing.

## Recovery

If a GitHub write fails, the importer stops and prints `NOT CAPTURED` followed
by the complete title, body, and label. Issues completed earlier in that batch
already have local receipts. Fix GitHub access and rerun the same command; the
completed IDs will be skipped.

Useful checks:

```bash
x-bookmarks doctor
gh issue list --repo sethkvam/todo --state all --limit 20
```

To remove the xurl token for this X account, first inspect the configured
username with `xurl auth status`, then run:

```bash
xurl auth clear --oauth2-username YOUR_USERNAME
```

This leaves the importer's non-secret user configuration and capture receipts
in place. Revoke the app separately in X if the grant itself must be
invalidated.

## Validation

From the repository root:

```bash
python3 -B _scripts/test-x-bookmarks.py
bash -n STOWED/x-bookmarks/.local/bin/x-bookmarks _scripts/stowfile.sh
shellcheck STOWED/x-bookmarks/.local/bin/x-bookmarks _scripts/stowfile.sh
bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md
git diff --check
```

The tests use synthetic API responses and temporary state. They do not access
X, GitHub, xurl credentials, or live bookmarks.
