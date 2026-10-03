# Inbox workflow atlas

Open [the interactive HTML](inbox-workflows.html) in a browser. It is a standalone
page with embedded data and no network or runtime dependencies. Select a workflow
to highlight its components, use **Next** or the numbered sequence to inspect a
handoff, and select a component to see its responsibilities and source files.

The atlas covers the Inbox app and its directly connected host tools. Cards group
logical components, Swift targets, the InboxCore package and external dependencies;
they are not a claim that every directory is a separately packaged library.
The repository-wide provisioning diagram remains in
[system-overview.md](../../../../architecture/system-overview.md).

## Update the map

Edit [inbox-workflows.json](inbox-workflows.json), then run from the repository root:

```bash
python3 _scripts/render-inbox-workflows.py
python3 _scripts/render-inbox-workflows.py --check
```

The renderer validates component/flow IDs, step references and source-file paths,
then replaces the HTML's embedded JSON. `--check` also catches an out-of-date
embedded copy. Edit the HTML directly to change the viewer; rebuilding preserves
everything outside the data block. No package installation is needed.

The document uses schema version 1:

- `lanes`: stable `id` and display `name` for each map column.
- `components`: `id`, `lane`, `name`, `kind`, `summary` and repository-relative
  `sources` paths. Use a real ownership boundary and keep its source evidence current.
- `flows`: `id`, `category`, `title`, `summary`, `outcome`, `note` and ordered `steps`.
- Each step: `from`, `to`, `title`, `payload` and `detail`. Endpoints reference
  component IDs. Repeated handoffs and self-transitions are supported. A step that
  summarizes another workflow names that route in its explanation.
- `sourceCommit`, `updated`, `scope` and `evidence` record what was inspected and
  the limits of the evidence. These fields are maintained manually with the flows.

In the viewer, **JSON source** shows an excerpt and offers full JSON download or
local file loading. Loading previews a document in memory; it does not overwrite
repository files. Invalid JSON or unresolved step references leave the current
map intact. Loaded text is rendered as text, not executable markup.

The selected workflow and step are encoded in the URL fragment, for example
`inbox-workflows.html#watch-capture/3`. Step `0` shows the complete route.

Source-derived flows document the code at the recorded commit. They do not
establish that an operator has activated a service, completed a migration, or
verified a live device. Existing evidence is recorded in
[SCAFFOLD-VERIFICATION.md](../../apps/Inbox/SCAFFOLD-VERIFICATION.md).
