---
status: accepted
---

# Separate link reading from approved todo capture

On 2026-09-16, the owner chose automatic collection of web links from an explicitly selected self-conversation into a private reading list, with one unread list and actions to open, mark read, or dismiss. Requiring approval before a link could enter this list would add a selection step before the intended reading review; collection therefore represents reading intent rather than approval to create a task.

This creates a separate link-reading boundary alongside ADR-0002: existing todo capture and external publication retain their approval requirements. It reopens the previous assumption that every locally saved iMessage-derived item must first be approved as a task. This decision does not select a second database.

In the next interview round, the owner allowed account-based synchronization of extracted URLs and reading status so previously synced links remain usable on iPhone while the collecting Mac is unavailable. Surrounding iMessage text stays on the Mac. ADR-0004 subsequently selects private CloudKit; this permission does not authorize disclosure of message bodies or publication of links to a public destination.
