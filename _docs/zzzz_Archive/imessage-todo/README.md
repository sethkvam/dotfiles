# Archived iMessage Todo

Retired on 2026-10-02 because the project is no longer used.

This archive contains the iMessage importer, SQLite inbox and web app,
`todo-shortlist`, the native Mac/iPhone/Watch Inbox app, their tests and fixtures,
and the project guides and workflow atlas. It is outside active Stow provisioning
and the repository's `_scripts/check.py` validation command.

The original directory layout is preserved. Historical commands and source paths
are relative to this directory; change into it before consulting those commands:

```bash
cd _docs/zzzz_Archive/imessage-todo
```

- [Ingestion guide](_docs/imessage-todo-ingestion.md)
- [Inbox operations](_docs/imessage-todo-inbox-operations.md)
- [Native Inbox app](apps/Inbox/README.md)
- [Todo shortlist](_docs/todo-shortlist.md)
- [Workflow atlas](_docs/architecture/inbox-workflows.md)
- [Historical glossary](_docs/glossary.md)
- [Retired approval ADR](../../../docs/adr/0002-require-local-approval-for-imessage-todo-capture.md)

The guides retain their original implementation and validation claims as history.
Local databases, configuration, backups, credentials, and device state are not
part of this source archive. Retiring the source does not authorize deleting that
private data or changing external GitHub/Linear issues or Tailscale settings.
