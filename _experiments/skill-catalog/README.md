# Skill cabinet experiment

A local SQLite catalog and loopback web UI for seeing, saving, resetting, and
reapplying the skills Codex and Claude Code load, and for reading and editing
their instruction and configuration files. This is the experiment associated
with [Claude setup issue 03](../../.scratch/claude-setup/issues/03-starter-skills.md);
the current layout comes from [skill cabinet issue 04](../../.scratch/skill-cabinet/issues/04-ux-overhaul-and-config-files.md).

The separate **For consideration** page imports selected Later links as review
candidates. See the [integration design](../../.scratch/skill-cabinet/spec.md).

## Open on iPhone or Mac

With Tailscale connected, open
**[Skill cabinet](https://your-mac.your-tailnet.ts.net/)**.
On iPhone, open it in Safari; use **Share → Add to Home Screen** for a shortcut.
The Mac must be awake with Tailscale and the cabinet server running.

Start the server from the dotfiles root with its private HTTPS origin:

```sh
bun _experiments/skill-catalog/catalog.ts serve --allow-origin https://your-mac.your-tailnet.ts.net
```

The same server also opens locally at **http://127.0.0.1:4317**.
Stop a foreground server with Ctrl-C. If port 4317 is already occupied, stop its
existing cabinet process first. A server started without `--allow-origin`
returns **403 Allowed host required** through Tailscale; restart it with the
command above.

The existing Tailscale route forwards HTTPS port 443 to this server. Inspect
the routes before first-time setup; configure only the root handler so sibling
paths and Later's separate port are preserved:

```sh
tailscale serve status
tailscale serve --bg --https=443 --set-path=/ http://127.0.0.1:4317
```

This mapping is tailnet-only. Disable just the cabinet's root handler with
`tailscale serve --https=443 --set-path=/ off`.
[Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve)
terminates HTTPS and proxies to the HTTP server bound to loopback.
Serve's `--bg` persists the proxy route; it does not start or keep the Bun
server running after a reboot.

For Mac-only use, run `bun _experiments/skill-catalog/catalog.ts serve` and open
**http://127.0.0.1:4317**. No package install, build, account, or model API is
needed. **Check for updates** is the only network action. The implementation uses Bun's SQLite driver,
YAML/TOML parsers, HTTP server, and browser JavaScript. It was verified with
**Bun 1.4.2**.

The default database is
`_experiments/skill-catalog/data/catalog.sqlite3`. The entire `data/` directory
is ignored by Git; it contains local paths, skill instructions, and saved
preferences. Keep the SQLite file and its WAL sidecars together when the server
is running, or stop the server before copying the directory.

## Try it

The cabinet has five tabs.

1. **Installed** shows what one agent sees now, globally or in one project:
   local skills that are on, local skills that are off, and skills from plugins
   and providers. Choose **Claude Code** or **Codex** and a place.
2. **Save as profile** records the local skills that are on as a profile
   (including Claude's `name-only` and `user-invocable-only` modes).
3. **Turn all off…** offers to save that profile first, then previews one
   settings change that sets every exposed local skill to off. Skill folders
   and links stay in place; plugins and synced skills stay with their provider.
4. To bring skills back, choose a saved profile in **Apply profile** (or in the
   callout shown when nothing is on) and apply it. **Undo** reverses the latest
   change for that agent and place.
5. **Library** lists one row per skill (see [copies](#copies-and-outdated-versions)).
   Choose a skill for its instructions, copies, provenance, updates, groups,
   and connections. By default it hides cached plugin files that no agent
   has installed; **Show** → **Everything** includes them.
6. **Profiles** groups saved profiles by agent and place. **Choose skills**
   opens the Library in edit mode with checkboxes and a sticky Save bar;
   **Preview and apply**, **Rename**, and **Delete** act on the profile.
   **New profile** can start from what is on now.
7. **Instructions & config** lists the AGENTS.md, CLAUDE.md, and settings files
   for each place and which agent reads each one. See
   [Instructions and configuration files](#instructions-and-configuration-files).
8. **History** lists every apply, reset, and file edit with **Undo**.

Every write is previewed (skills) or explicit (files), journaled in SQLite
before it happens, and undoable. Restart Codex or start a new Claude Code
session to load changes.

## Versions, customization, and where skills are installed

Each row shows its source, how it differs from upstream, which agents can see it,
and whether a newer upstream version exists. The skill details repeat this with
the evidence behind each label.

| Label | Meaning and evidence |
| --- | --- |
| Custom | Tracked in this repository with no lockfile entry or `UPSTREAM.md` |
| Modified | The folder differs from the `computedHash` the skills CLI recorded at install |
| Upstream copy | The folder matches that install hash, or is byte-identical to another locked install |
| Upstream · unverified | `UPSTREAM.md` names the source, but there is no install hash to compare |
| Provider | Bundled, synced, admin, or plugin skill; the provider owns its updates |
| Provenance unknown | No lockfile entry or upstream record, such as an untracked `~/.codex/skills` folder |

The install hash uses the skills CLI's own algorithm (sorted relative paths and
file bytes), so the comparison works offline. A project's own
`skills-lock.json` is used for skills in that project.

The **Installed** tab and the Library's **Show** filter separate Claude Code
from Codex; the place selector and the Library's location filter separate the
global scope (`~/.claude/skills`, `~/.agents/skills`, `~/.codex/skills`, and
installed plugins) from each project. Projects come from Codex trusted projects
in `~/.codex/config.toml`, the project keys in `~/.claude.json`, project working
sets, and search folders. Choose **Find more projects…** on the Installed tab to add search folders
such as `~/__projects`. The search looks up to four folders deep for
`.claude/skills` and `.agents/skills`, skips hidden and dependency folders, and
stops after 20,000 folders per search folder. Only directories that contain skill folders are listed.

Claude Code plugins come from `~/.claude/plugins/installed_plugins.json`, with
their enabled state from `enabledPlugins`. Their latest version is read offline
from the marketplace clone Claude keeps under `~/.claude/plugins/marketplaces`,
so it is as current as Claude's last marketplace refresh. Codex plugin skills
count as installed when `~/.codex/config.toml` lists the plugin; other cached
plugin files stay uninstalled.

**Check for updates** compares each locked or `UPSTREAM.md` skill folder at its
installed revision with the same folder at the upstream default branch, using
GitHub tree SHAs as `npx skills check` does. Without a recorded revision, an
unchanged local copy is compared directly by its Git tree hash. For changed
folders it also fetches the latest commit touching the folder and any version
declared in the upstream `SKILL.md` frontmatter (`metadata.version`). Each
repository's latest GitHub release is shown separately because a release can
include changes outside one skill. Custom and provider skills are not looked up.

The check reads public GitHub metadata only and never changes skill files. It
uses `GITHUB_TOKEN` or `GH_TOKEN` when set. Otherwise it starts anonymously and
switches to `gh api` when GitHub's anonymous limit of 60 requests per hour runs
out. A full check of this repository's sources takes roughly 60–100 requests,
so an authenticated `gh` session or token is needed for a complete result.
Results stay with the checked revision and install hash: after a local edit or
reinstall, the earlier result is hidden until the next check.

## Context cost

The Library's **Context** chips show what each skill's catalog line costs in
the first request of the newest recorded Codex and Claude Code session, as
measured by the [context stack](../../_scripts/context-stack/README.md):
`Codex ≈74` is an estimate (characters ÷ 4) and `Claude 96` is a figure from
Claude's `/context` report. A grey **not listed** chip means that agent's
catalog leaves the skill out. This happens when the skill is absent from the
recorded catalog or settings now turn it off. **no session** means there is
nothing recorded to measure. The skill panel's **In context** section repeats
the numbers with their basis and the file's time. Refresh by hand from the
dotfiles root with `make cabinet-context-cost`
(`CONTEXT_STACK_CWD=DIR` for another project, `CONTEXT_REPORT=FILE` for measured
Claude numbers). It writes `data/context-cost.json` next to the database, and
`GET /api/context-cost` serves it, or `{}` before the first run. The cabinet
never runs the context stack, and the context stack only reads the cabinet
database. Its skill rows link here as `#library?skill=<id>`, or
`#library?q=<name>` when it found no id.

## Bring skill discoveries from Later

1. In Later, assign skill-related links to a category such as **Agent skills to
   consider**. Open **For consideration** from the cabinet's header tabs.
2. Choose **Connect Later**. Check the Mac library folder (normally
   `~/Library/Application Support/LaterLocal`, entered as an absolute path) and
   Later web address. The collector on the same Mac must be running. The defaults
   use local port 8766, or the cabinet's configured private HTTPS host on port 8766.
3. **Find categories**, select the intended category, then **Use this category**.
   Connections are bound to the canonical library folder and collector account.
   Only exact category assignments are selected; child categories are independent.
4. **Import from Later** opens a preview. Choose the links, then **Import selected**.
   New links start checked. Existing candidates start unchecked; selecting them
   refreshes source details while retaining notes and review decisions. Imports
   deduplicate exact URLs within a source/account, including resent links.
5. **Review candidate** saves notes and a New, Reviewing, or Dismissed status.
   Source links and **Open in Later** retain the article's provenance. A reading
   link may describe several skills and still needs investigation.
6. After separately installing and reviewing a skill, choose **Adopted**, rescan
   local definitions, select the definition, and confirm the match. Saving checks
   its current file hash against the scan. Adopted items move into review history.
   Use the collection's profile preview and Apply to change agent visibility.

Candidates live outside skill/profile counts and cannot enter an activation plan.
Import and review write only the cabinet database. They do not install a skill,
fetch linked pages, invoke a model, or change Later reading decisions, notes, or
category assignments. Removed source links remain in the review history.

The adapter uses only Later's `identity` and account-bound `occurrences` commands
over its private, same-user Unix socket. The collector sends link occurrences;
the cabinet retains only the selected category's URL, title, date, reading state,
and occurrence identity. Source-message IDs, unrelated links, and private text
bodies are excluded from storage and browser replies. Category names and IDs are
listed during setup. The reply limit is 8 MiB with a 15-second deadline; a selected
category can contain at most 1,000 unique links. A larger library may need a future
filtered collector export, even when its selected category is small.

An import preview expires after ten minutes or a server restart. Import rechecks
the source account, category, connection revision, and selected link details.
If they changed, refresh the preview. Unavailable collectors leave saved reviews
intact. Concurrent review changes require reloading the saved review; unsaved
notes remain in the dialog until you explicitly replace them.

### Copies and outdated versions

Copies of one skill form a family: the same name from the same source, or a
copy with no recorded provenance whose name matches exactly one sourced skill.
The Library shows one row per family. A copy is folded into another copy when

- it has the same files (any copy, customized or not), or
- it has no local edits and the other copy is provably newer: a higher declared
  or plugin package version, or an update check that found the other copy
  matches upstream while this one is behind.

"No local edits" means it matches its lockfile install hash, is provider
content, or an update check matched it byte-for-byte to an upstream revision.
For copies with no recorded provenance, the update check compares their Git
tree with the folder at upstream HEAD and its last 20 commits. Modified and
custom copies, and copies that cannot be proven unmodified, keep their own row.
Folding only changes the listing: no files are removed. **Show older copies**
lists folded copies; each skill's details list every copy and why it is folded.

Schema version 3 adds `later_sources` and `skill_candidates` while retaining
existing profiles, groups, and apply history. Version 4 adds customization
columns and `upstream_status`. Version 5 adds family columns, the update
check's exact-match flag, and per-skill listing modes in profiles. Back up the database with the server stopped
before switching versions; older cabinet code rejects a newer schema.

## Instructions and configuration files

The **Instructions & config** tab lists these files for the global place and
each project the cabinet knows (projects with skills and Codex trusted
projects), and states which agent reads each:

| Place   | Claude Code                                                                                           | Codex                                                               |
| ------- | ----------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------- |
| Global  | `~/.claude/CLAUDE.md`, `~/.claude/rules/*.md`, `~/.claude/settings.json`                              | `~/.codex/AGENTS.override.md` or else `~/.codex/AGENTS.md`, `~/.codex/config.toml` |
| Project | `CLAUDE.md`, `.claude/CLAUDE.md`, `CLAUDE.local.md`, `.claude/settings.json`, `.claude/settings.local.json`, and `AGENTS.md` when no CLAUDE file is present | `AGENTS.override.md` or else `AGENTS.md`, `.codex/config.toml` (trusted projects) |

Claude's `AGENTS.md` rule follows the **Project instructions** setting
(`pluginConfigs` → `cc-plugin-agents-md@builtin` in `~/.claude/settings.json`).
`@path` imports in files Claude reads are listed and followed up to four hops,
skipping code spans and fenced blocks, so a shared `~/.agents/AGENTS.md`
imported by `~/.claude/CLAUDE.md` appears as imported. Only the project root
is checked; nested and parent-directory instruction files are not listed. See
[Codex AGENTS.md](https://developers.openai.com/codex/guides/agents-md) and
[Claude Code memory](https://code.claude.com/docs/en/memory).

Saving a file is a journaled write like Apply. The server accepts only a path
from that list, rejects invalid JSON or TOML, and refuses the write if the file
changed since it was opened. A Stow link is written at its resolved path in
this repository (commit to keep the change) and stays a link. A missing file is
created; Undo in **History** restores the exact earlier bytes or removes the
created file. `~/.claude.json`, credentials, and files outside the list are
never read or written.

## Activation and recovery

**Saving and previewing only write the catalog. Apply is an explicit step.**
Each apply stores exact settings bytes, permissions, and link snapshots in the
private SQLite database before changing files. Settings writes use a temporary
file and rename; a write failure rolls completed changes back. Undo checks the
whole run before restoring anything and stops if later edits would be overwritten.
Interrupted applies or undo operations remain in history for recovery with Undo.
Recover an interrupted operation before applying another profile.

Existing skill folders and links are never replaced or removed by Apply. Unselected
exposed local skills are disabled through settings. Undo removes only links that
the selected apply created, restores settings exactly, and removes empty directories
it created. Provider-managed skills and Claude's `synced` folder stay with the provider.
Choosing skills for a profile edits the saved profile only; only Apply changes the target agent.

Codex entries are merged by exact path, including observed aliases. Unrelated
settings values and Claude hooks/permissions are preserved. Bun's supported TOML
serializer regenerates Codex comments and formatting; the preview states this
before Apply. Undo restores the original file including comments. Invalid settings,
duplicate Codex paths, settings symlinks, and writes through Stow-folded parent
directories block Apply. Resolve their ownership manually, then preview again.

Backups are stored in `activation_runs`, never returned through the HTTP API.
The database and its WAL sidecars use owner-only permissions. Keep this local
database private: backups can include private host settings. The initial schema
upgrades in place; existing skills, groups, and profiles are retained.
Claude setup issue 03's actual host adoption and fresh agent-session verification remain pending.

The repository is the record for Claude's kept skills: the tracked links in
`STOWED/agents/.claude/skills/` are restored by `_scripts/stowfile.sh`. Use Apply
to try a skill on this Mac; to keep it, add its link there and restow. A link
created by Apply and a tracked link to the same shared folder resolve to one
skill, and restowing leaves cabinet-created links in place. Turning skills off
through `skillOverrides` stays a host choice. Apply keeps a selected skill's
`name-only` or `user-invocable-only` mode and writes `off` for deselected skills.
A `SKILL.md` without `name` is cataloged under its folder name, as Claude does.

Profiles select **local skills**. Bundled/system, admin, plugin-cache, and
Claude-synced definitions are inspectable, but their activation stays with the
provider. A cached plugin is not proof of installation or session availability.
Tool-dependent and agent-specific instructions still need compatibility review.

The **AI decisions** group contains `typesafe-ai`, `research`, and `useful-tests`
as optional companions. TypeSafe is installed in the shared global Stow library
at `STOWED/agents/.agents/skills/typesafe-ai`, exposed to Codex through the existing
`~/.agents/skills` links. Its upstream revision is recorded in the skill lockfile.
The [project instructions](AGENTS.md) require consulting that skill for cabinet
work. Claude exposure can be previewed through a Claude profile.

The installation was verified with the existing skills CLI workflow:

```sh
cd STOWED/agents
DISABLE_TELEMETRY=1 DO_NOT_TRACK=1 npx --yes skills@1.7.0 add typesafe-ai/skills --skill typesafe-ai --agent codex --copy --yes
```

The installer operates inside the tracked Stow package; the existing Stow links
provide global exposure. This installs development instructions, with no TypeSafe
SDK, credentials, or inference requests. A possible future semantic skill-suggestion
pilot is described in [Jev issue 01](../../.scratch/jev/issues/01-explore-jev.md).
TypeSafe's [skill-suggestion cookbook](https://docs.typesafe.ai/cookbooks/skill_suggestion)
is a relevant starting point for that evaluation; its results need verification
against this cabinet's skills and tasks.

The experiment defaults to a dark palette. **Dark mode** in the header toggles
between dark and light; the choice is saved in this browser when local storage
is available. Tabs are URL fragments (`#overview`, `#library`, `#profiles`,
`#configs`, `#history`), so Back and reload keep the place.
`#library?skill=<id>` opens that skill's details and `#library?q=<text>` fills
the Library search; closing the details drops the link from the address. Skill details open
in a modal side panel; closing it returns focus to the originating row. Form
errors stay in the form, and loading failures offer a retry. Touch layouts use
larger controls and wrapping action rows to accommodate enlarged text.

iPhone layouts reserve safe areas, use dynamic viewport heights, and keep text
fields at least 16px to avoid Safari focus zoom. Hover effects apply to precise
hovering pointers; buttons retain press feedback on touch screens. Browser
chrome follows the selected header theme. Physical iPhone keyboard, landscape,
and Home Screen checks still require a device.

The [accessibility fixes and re-audit](.context/audit-2026-09-29.md) of the pre-tab layout include
measurements and screenshots. The [original audit](.context/audit-2026-09-29-before.md)
is preserved for comparison. VoiceOver, native browser zoom, and physical
touch-device verification remain untested.

Global profiles affect every project that inherits them. A project profile's
preview includes local links and project visibility settings for globally
exposed local skills. Agent trust, configuration precedence, and existing
project settings apply. This prototype does not validate a real agent session,
launch an agent, or promise isolation from global provider skills.

## Catalog model

See [schema.sql](schema.sql) for the complete relational model.

| Table                        | Purpose                                                               |
| ---------------------------- | --------------------------------------------------------------------- |
| `skills`                     | One definition per canonical `SKILL.md` path, including local content |
| `exposures`                  | Observed Codex/Claude paths, scope, and visibility settings           |
| `groups`, `group_skills`     | Editable many-to-many skill batches                                   |
| `relationships`              | Directed typed relationships with evidence                            |
| `profiles`, `profile_skills` | Agent + global/project target, selected definitions, listing modes    |
| `activation_runs`            | Durable apply, reset, file edit, and undo history with private backups |
| `upstream_status`            | Latest upstream state per skill from the last update check            |
| `later_sources`              | Explicit library/account/category connections for candidate imports   |
| `skill_candidates`           | Imported link provenance, review notes/status, and verified local links |
| `meta`                       | Import time, roots, warnings, and initial-seed marker                 |

Symlinked copies of the same file share one skill record. Different files or
versions sharing a skill name stay distinct; profiles reject duplicate selected
names. Missing sources remain in saved profiles and generate preview blockers.
Rescans refresh imported metadata and inferred mentions, preserving user groups,
profiles, and explicit relationships.

Metadata is evidence-based:

- **Author** comes from declared frontmatter when present, otherwise the
  lockfile/upstream repository owner, otherwise a known provider. The basis is
  recorded; repository ownership is not a verified individual authorship claim.
- **Version** is the declared version only, or SQL `NULL`. Upstream revision,
  plugin package identifier, installer hash, and current `SKILL.md` SHA256 are
  separate fields. The installer hash shows local modification; freshness
  comes from the explicit update check.
- **Last update** is the last local Git commit touching the tracked skill
  directory, falling back to the file's modification time. Epoch archive times
  are stored as an empty timestamp with an explicit unknown basis. These are
  local timestamps, not the upstream's latest release dates.
- **Mentions** come from explicit named references in local instructions and
  do not establish a dependency. Starter membership comes from Claude setup issue 03. Other
  seeded groups are suggestions, saved once and then editable.

Imports read only designated skill roots: tracked shared/Codex/OpenCode skills,
home shared/Codex/Claude skill folders, Codex plugin caches, installed Claude
Code plugins, `/etc/codex/skills` if available, and the skill folders of
discovered projects. Hidden staging/trash directories are skipped; the Codex
`.system` folder is included. Only the selected agent settings files, skill
lockfiles, plugin install records and marketplace manifests, and the project
keys of `~/.claude.json` are parsed. Credentials, session history, and other
project contents are outside the import.

## CLI and validation

```sh
# Refresh SQLite without starting the UI.
bun _experiments/skill-catalog/catalog.ts scan

# Rescan, then compare installed skills with upstream on GitHub.
bun _experiments/skill-catalog/catalog.ts updates

# Print a saved profile's plan without writing agent configuration.
bun _experiments/skill-catalog/catalog.ts plan --profile starter-claude

# Apply/undo and synthetic Later regression checks in temporary directories.
bun test _experiments/skill-catalog/catalog.test.ts _experiments/skill-catalog/later.test.ts

# Disposable browser demo on port 4318. Connect the printed fixture library path.
# Ctrl-C removes its temporary database and synthetic collector.
bun _experiments/skill-catalog/fixtures/serve.ts
```

`--db`, `--repo`, `--home`, and `--port` provide explicit experiment/fixture
locations. The server binds only to `127.0.0.1`. Same-origin/Host checks and a
custom JSON request header protect catalog mutations from other websites.
`--allow-origin` optionally permits one exact origin through a private proxy;
cross-origin writes still fail and wildcard hosts are unsupported.
For HTTPS terminated by the proxy, `X-Forwarded-Proto: https` is honored only
when the request host exactly matches the configured HTTPS origin.
Apply accepts a one-use server-issued preview ID, never client-provided file paths.
Undo accepts only an existing activation-run ID. Preview IDs expire on server restart;
undo history survives restarts. A later apply can prevent Undo of an earlier one
until the later apply has itself been undone.
Skill instructions are rendered as text, never executed or interpreted as HTML.
No telemetry, external assets, service worker, or public deployment is involved.

Example SQLite inspection:

```sql
SELECT name, author, author_basis, version, revision, updated_at, updated_basis
FROM skills WHERE available = 1 ORDER BY name;

SELECT g.name AS skill_group, s.name AS skill
FROM group_skills gs
JOIN groups g ON g.id = gs.group_id
JOIN skills s ON s.id = gs.skill_id
ORDER BY g.name, s.name;
```

Current official configuration references:

- [Codex skills](https://developers.openai.com/codex/skills): symlink discovery
  and `[[skills.config]]` visibility entries. Merge by existing path; do not
  blindly append duplicate entries. Restart after configuration changes.
- [Claude skills](https://code.claude.com/docs/en/skills): personal/project
  skill locations, `skillOverrides`, and ownership of the reserved `synced`
  directory. Merge selected keys into existing settings and preserve other
  settings and provider-managed files.
- [Bun SQLite](https://bun.com/docs/runtime/sqlite),
  [YAML](https://bun.com/docs/runtime/yaml),
  [TOML](https://bun.com/docs/runtime/toml), and
  [HTTP server](https://bun.com/docs/runtime/http/server).

Next experiment: decide whether profiles should remain independently selected
per agent or share a reusable base, then implement a small reviewed apply path
with exact merges and recovery. The current catalog keeps that decision open.
