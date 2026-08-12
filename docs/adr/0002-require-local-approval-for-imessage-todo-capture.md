---
status: accepted
---

# Require local approval for iMessage todo capture

iMessage content will be reviewed in a local picker and must be explicitly approved before any part of it is sent to GitHub. Automatic bulk import and implicit dismissal were rejected in favor of a three-way Create, Dismiss, or Pending decision because an external disclosure is harder to reverse than repeating a local review; for per-link candidates, only the approved URL and non-URL note may cross the boundary, while other links and conversation identifiers remain local.
