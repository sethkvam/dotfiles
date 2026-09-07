---
status: accepted
---

# Require local approval for iMessage todo capture

iMessage content will be reviewed in a local picker and must be explicitly approved before any part of it is sent to GitHub. Automatic bulk import and implicit dismissal were rejected in favor of a three-way Create, Dismiss, or Pending decision because an external disclosure is harder to reverse than repeating a local review; for per-link candidates, only the approved URL and non-URL note may cross the boundary, while other links and conversation identifiers remain local.


## SQLite capture clarification (2026-09-06)

Local approval may save the exact approved task content into the owned inbox.
Pending and dismissed content remains only in Messages. Saving locally does not
authorize external publication: GitHub promotion requires a separately inspected,
revision-bound outgoing draft and explicit confirmation. The browser manages approved
items/manual captures and has no Messages discovery endpoint. See
[`_docs/imessage-todo-sqlite-app-plan.md`](../../_docs/imessage-todo-sqlite-app-plan.md).
