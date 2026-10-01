# Skill cabinet experiment

A local SQLite catalog and loopback web UI for choosing skill working sets for
Codex and Claude. This is the experiment associated with
[TODO 03](../../_docs/todos/claude-setup_01-25/03-starter-skills.md).

From the dotfiles root, using the existing Bun installation:

```sh
bun _experiments/skill-catalog/catalog.ts serve
```

Open **http://127.0.0.1:4317**. Stop the server with Ctrl-C. No package install,
build, account, model API, or network fetch is needed. The implementation uses
Bun's SQLite driver, YAML/TOML parsers, HTTP server, and browser JavaScript.
It was verified with **Bun 1.4.2**.

For mobile access through an already connected Tailscale network, start the
loopback server with one explicit private origin, then proxy that port:

```sh
bun _experiments/skill-catalog/catalog.ts serve --allow-origin http://your-mac.your-tailnet.ts.net:4317
tailscale serve --bg --http=4317 http://127.0.0.1:4317
```

Open **http://your-mac.your-tailnet.ts.net:4317/** with Tailscale connected.
This mapping is tailnet-only; the Mac and catalog server must remain running.
Disable just this mapping with `tailscale serve --http=4317 off`.
[Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve)
supports HTTP proxies; the connection between devices is encrypted by Tailscale.
The default server command continues to accept only loopback hosts.

The default database is
`_experiments/skill-catalog/data/catalog.sqlite3`. The entire `data/` directory
is ignored by Git; it contains local paths, skill instructions, and saved
preferences. Keep the SQLite file and its WAL sidecars together when the server
is running, or stop the server before copying the directory.

## Try it

1. Open **Five starter skills**. Both starter profiles contain `i-have-adhd`,
   `diagnosing-bugs`, `pr-writing`, `progress-check`, and `useful-tests`.
2. Choose a profile, tick skills, or select/deselect a visible batch. Author,
   source, and text filters narrow the batch. **Save selections** persists the
   profile in SQLite.
3. Choose a skill to read its description, instructions, provenance, observed
   exposure, groups, and associated skills.
4. Edit suggested groups or create your own. Group membership is independent
   of profile selection. Add `complements`, `alternative`, or `requires`
   relationships with a reason. An unsatisfied explicit requirement blocks a
   clean activation preview; it does not silently select another skill.
5. Create another profile for Codex or Claude, globally or for an existing
   absolute project directory. A rescan imports that project's skill folders.
6. **Preview changes** saves the current selection and displays proposed links,
   a settings fragment to merge, and any conflicts. Download the JSON plan if
   useful.

**Saving and previewing only write the catalog.** There is no apply endpoint.
The experiment never edits agent settings, installs/removes skills, changes
Claude's `synced` folder, or automatically reconciles anything. Applying a
reviewed plan is a future, separately chosen step. TODO 03's live links remain
pending.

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
pilot is described in [TODO 28](../../_docs/todos/28-explore-jev.md).
TypeSafe's [skill-suggestion cookbook](https://docs.typesafe.ai/cookbooks/skill_suggestion)
is a relevant starting point for that evaluation; its results need verification
against this cabinet's skills and tasks.

The experiment defaults to a dark palette. **Dark mode** in the header toggles
between dark and light; the choice is saved in this browser when local storage
is available. Keyboard users can open a
skill with Enter; narrow layouts move focus into its details, and **Back to
collection** returns to the originating skill. Form errors stay in the form,
and loading failures offer a retry. Touch layouts use larger controls and
wrapping action rows to accommodate enlarged text.

The [accessibility fixes and re-audit](.context/audit-2026-09-29.md) include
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
| `profiles`, `profile_skills` | Agent + global/project target and selected definitions                |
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
  separate fields. The installer hash is provenance, not a freshness check.
- **Last update** is the last local Git commit touching the tracked skill
  directory, falling back to the file's modification time. Epoch archive times
  are stored as an empty timestamp with an explicit unknown basis. These are
  local timestamps, not the upstream's latest release dates.
- **Mentions** come from explicit named references in local instructions and
  do not establish a dependency. Starter membership comes from TODO 03. Other
  seeded groups are suggestions, saved once and then editable.

Imports read only designated skill roots: tracked shared/Codex/OpenCode skills,
home shared/Codex/Claude skill folders, Codex plugin caches, `/etc/codex/skills`
if available, and the skill folders of explicitly registered project profiles.
Hidden staging/trash directories are skipped; the Codex `.system` folder is
included. Only the selected agent settings files and the tracked skill lockfile
are parsed. Credentials, session history, and arbitrary project contents are
outside the import.

## CLI and validation

```sh
# Refresh SQLite without starting the UI.
bun _experiments/skill-catalog/catalog.ts scan

# Print a saved profile's plan without writing agent configuration.
bun _experiments/skill-catalog/catalog.ts plan --profile starter-claude

# Meaningful fixture checks, writing only temporary directories.
bun test _experiments/skill-catalog/catalog.test.ts
```

`--db`, `--repo`, `--home`, and `--port` provide explicit experiment/fixture
locations. The server binds only to `127.0.0.1`. Same-origin/Host checks and a
custom JSON request header protect catalog mutations from other websites.
`--allow-origin` optionally permits one exact origin through a private proxy;
cross-origin writes still fail and wildcard hosts are unsupported.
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
