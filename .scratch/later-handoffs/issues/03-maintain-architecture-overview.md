# 03: Maintain Later's architecture overview in its own repository

Category: enhancement
Status: needs-triage
State: open
Owner: sethkvam/later
Blocked by: None.

## Scope

Create a maintained architecture overview in the standalone Later repository.
The old Dotfiles system diagram contained a ReadingList section outside the
extracted app directory. Its historical snapshot is preserved in the
[ReadingList archive](../../../_docs/zzzz_Archive/reading-list/architecture-at-extraction.md).
Later already retains its original ingestion design and ADRs.

## Acceptance criteria

- [ ] Work from the standalone Later checkout and read its repository instructions.
- [ ] Derive the current diagram from tracked `mac/`, `phone/`, `shared/`,
      `analytics/`, `web/`, and `scripts/` sources and the relevant ADRs.
- [ ] Describe current process ownership, persistence, configuration, external
      services, and validation paths; label manual and unverified behavior.
- [ ] Use the archived diagram as historical evidence and update paths and
      relationships that changed after extraction.
- [ ] Link the maintained overview from Later's documentation and validate its
      Mermaid syntax and source references.
- [ ] Record the canonical Later path here; keep Dotfiles' overview limited to
      the external ownership boundary and archive pointer.

## Comments

2026-10-03: Captured at the owner's request following the ReadingList cleanup
audit. The historical diagram is preserved and renders successfully; the
current overview still belongs in Later.
