# Later — native self-text reading library

For a local, one-row-per-link SQLite copy, see [analytics](analytics/README.md).

The selected native Mac utility direction is [Variant A — Compact dialogs](docs/COMPACT-DIALOGS.md).

A native SwiftUI Library for Mac and iPhone with Unread Links and Unread Texts. Texts stay on the Mac; the iPhone text section awaits specific sync approval. Open visits the original website and
keeps a link unread. Mark read and Dismiss move it to searchable History; Restore
and immediate Undo recover it. A later self-text resurfaces the exact URL.

**Runnable local build; live Messages and private CloudKit are not yet verified.**
Use synthetic demo data until you perform the owner setup and live checks.

## Build and launch

The verified `b32b0149` Mac build is installed at
`~/Applications/LaterMac.app` with ad-hoc signing. Follow the
[Mac update runbook](docs/UPDATE-MAC.md) to build, back up, replace, and verify
future versions.
Launch the installed app's synthetic library:
`open ~/Applications/LaterMac.app --args --demo`.
The final phone build is also installed on the iPhone 18 Pro simulator.
These are local validation installations, with no cloud provisioning.

Xcode 27 was used for verification. Deployment targets are macOS 14 and iOS 17.
The checked-in project requires no third-party project generator or dependency
installation. Use full Xcode, not Command Line Tools, in `DEVELOPER_DIR`.

From this repository:

```sh
apps/ReadingList/scripts/build.sh test
apps/ReadingList/scripts/build.sh mac
open /tmp/reading-build/Build/Products/Debug/LaterMac.app --args --demo
apps/ReadingList/scripts/build.sh phone
```

For focused core checks, pass Swift test arguments, for example
`bash apps/ReadingList/scripts/build.sh test --filter ContentExtractionTests`.
Builds and tests print a compact result with elapsed seconds and a unique absolute
path to the full local stdout/stderr log. Failures preserve the command exit status
and show a bounded diagnostic excerpt. See [validation guidance](AGENTS.md) for
choosing checks and enabling host WebKit tests.

For focused Mac UI tests, use the [Mac XCTest execution workflow](docs/VALIDATION.md#mac-xctest-execution-workflow)
through narrowly approved host execution in Codex or local Terminal/Xcode.
The recorded host run passed one synthetic test; the sandbox blocked test-service
communication. Full-suite coverage remains separate.

For iPhone simulator, open `apps/ReadingList/ReadingList.xcodeproj`, choose
**LaterPhone** and an installed iPhone simulator. Add `--demo` under Scheme > Run >
Arguments. Run. To install the command-line build into a booted simulator:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun simctl install booted /tmp/reading-phone-build/Build/Products/Debug-iphonesimulator/LaterPhone.app
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun simctl launch booted com.sethkvam.Later.phone --demo
```

Without `--demo`, Debug opens an empty local library. It never starts CloudKit.
Mac stores live under `~/Library/Application Support/LaterLocal`, `LaterDemo`,
or `LaterCloud/accounts`, according to build/mode. Mac source access happens only after the owner's explicit setup actions. Demo
stores are separate and never promoted to cloud. Normal demo relaunch preserves
reading decisions. `--ui-testing` uses an isolated disposable store; optional
`--empty-demo` / `--failure-demo` exercise those screens. A `--root PATH` override
is intended for isolated local fixtures.

After adding files, run `python3 apps/ReadingList/generate-project.py`. Only the
listed native directories enter targets; `prototype/` remains reference-only.

## Ownership and data

- `Core/`: exact URL identity, deterministic event projection, SQLite transaction
  envelope, durable outbox. Mac and iPhone share these rules.
- `Ingestion/`: read-only selected Messages adapter and native archive decoding.
  Synthetic fixtures cover compatibility; unknown private formats retry visibly.
- `Sync/`: real private CloudKit transport and the same fixture-tested coordinator.
  Immutable derived events prevent delayed actions clearing unseen occurrences.
- `Collector/` and `Runtime/`: one Mac writer, same-user local socket, background
  registration, independent collection/sync status, optional title enrichment.
- `UI/`: native sidebar/list/detail on Mac and list/detail sheet on iPhone.

Each source scan fully reconciles the admitted interval, initially two weeks.
Import previous month extends its floor one calendar month per action. Outgoing
GUIDs represent intent; received mirrors never create occurrences. A received-only
copy waits for its outgoing source. Non-link physical lines are stored locally on the Mac; message text is never logged or synchronized. See [local text collection](docs/TEXT-COLLECTION.md) and the [unapproved text-sync proposal](docs/TEXT-SYNC-PROPOSAL.md).

SQLite WAL/FULL transactions save source receipts, derived data, pending sync and
checkpoints together. Account files and pending queues remain isolated. Explicit
sign-out keeps the last library read-only; transient offline access permits local
decisions. A new account needs a fresh explicit source selection. Metadata never
changes a reading decision.

The bundled Mac collector keeps running when its window closes. Enable its
SMAppService background item for login/restart recovery after owner installation.
Phone sync runs on launch and approximately every minute while foreground;
collection checks approximately every five awake minutes and after Mac wake.
These are separate timing promises. There is no push-delivery deadline.

## Validation and operation

- [Evidence and limitations](docs/VALIDATION.md)
- [Owner signing, permissions, CloudKit and device setup](docs/OWNER-SETUP.md)
- [Shared contracts](docs/CONTRACT.md)
- [Occurrence/conflict and recovery ADR](../../docs/adr/0005-occurrence-events-and-single-writer-reading.md)
- [Selected reference prototype](prototype/README.md)

For a real collector-process smoke test using only a disposable synthetic store:
`python3 apps/ReadingList/scripts/collector-smoke.py`. It checks socket permissions,
account binding, single-writer exclusion, crash/restart replay, Undo, and failures.

No membership was purchased, no personal Messages database was inspected, and no
push, publication, TestFlight submission, or App Store submission occurred.


### Create items and write notes

Use **Create New** in Unread Links or Unread Texts. Both kinds have an editable
long-form **Notes** section. Notes and manual texts stay on their authoring device;
new links use the existing link sync. [Behavior and privacy](docs/MANUAL-ITEMS.md).

### Summary titles

Mac **Settings → Summaries** configures a local Keychain API key, model, pause state,
and monthly USD allowance ($1 initially). Saved public content gets concise list
headings; title edits and regeneration requests synchronize to the Mac through
private iCloud. The reader preserves source titles. [Contract and privacy](docs/SUMMARY-CONTRACT.md),
[setup](docs/OWNER-SETUP.md#configure-summary-titles). Live OpenAI/CloudKit acceptance
remains separate from synthetic tests and native UI checks.
