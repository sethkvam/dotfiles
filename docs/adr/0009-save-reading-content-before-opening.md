---
status: accepted
---

# Save reading content before opening

The owner approved this decision on 2026-09-20. It revises ADR-0006's
on-demand retrieval and live-embed behavior.

## Agreed decisions

- Download newly collected links automatically. Opening a saved copy makes no
  new content request to its website. Explicit Refresh replaces the saved copy.
- Save readable text and retrievable images, including X posts where possible.
  Video playback stays online. Clearly label content that cannot be saved.
- Download all now covers every library link, including History, on the current
  device. Skip saved copies and expose progress, cancellation, and retry.
- Each device downloads and stores its own copies. Content does not enter
  CloudKit. Library synchronization retains its existing ownership boundary.

This keeps reading independent of website availability after a successful
save. A live-embed reference does not meet the saved-copy promise. Public source
retrieval may fail; the interface must distinguish a saved copy from an
unavailable download. Downloading never marks a link read.

## Additional agreed decisions

- Retain saved copies until explicit removal. Show storage usage. If storage
  runs out, pause downloads and preserve existing copies rather than evicting.
- Resume unfinished downloads when Later next runs. Retry temporary failures
  up to three times with increasing delays, then offer Retry failed. Failed
  refreshes preserve the previous usable copy.
- Automatic downloads use Wi-Fi or unmetered connections. On cellular,
  Download all now offers an explicit Download using cellular choice.
- Newly collected, manually added, and newly synced links trigger automatic
  downloads. The pre-upgrade library waits for Download all now.
- Preserve readable partial saves and label missing media. If nothing readable
  succeeds, show Couldn't save with Retry and Open original. Never silently
  substitute a live embed.

## Final agreed behavior

- Mac downloads continue while the existing collector runs. iPhone downloads
  run while Later is active and resume next launch; uninterrupted background
  downloading is not promised.
- Opening an item without a saved copy shows download status and Download now.
  Download now prioritizes that item. Opening alone starts no website request.
- A partial save with readable text counts as downloaded. Show Some media
  unavailable and skip it in subsequent bulk downloads. Explicit Refresh
  retries missing media.
- Cancel stops the current batch and preserves completed copies. Explicitly
  canceled work does not resume next launch; interrupted active work does.
  Newly arriving links continue to download normally.
- Provide Remove download per link and Remove all downloads beside storage
  usage. Preserve library entries and reading history. Removed copies remain
  absent until an explicit download request.

## Confirmation

All interview choices are settled and the owner authorized implementation. This decision
supersedes ADR-0006's disposable-cache limits, opening-triggered downloads,
unattended retry exclusion, and live X embed default. Its account isolation,
exact-URL identity, local content boundary, and reading-decision separation
remain in force.

## Pre-implementation evidence

### 2026-09-20 owner amendment: live X alongside saved content

The owner requested the Twitter/X embed back in addition to downloaded content.
Opening a supported public X post now loads a separately labeled live embed below
the saved-copy area. It does not replace the downloaded text, mark the link read,
change download state, or supply summary-generation input. Reload live post affects
only the online embed. This explicitly supersedes the no-opening-request rule for
the separate X embed; ordinary article viewing remains local-only.

### Original baseline

Ordinary articles already reuse saved snapshots. ContentCache silently evicts
older records beyond 200 rows or 50 MiB. X snapshots contain only a reference,
and the reader loads a live embed each time. The existing service deduplicates
retrievals and allows two concurrent jobs, but has no bulk download queue.
