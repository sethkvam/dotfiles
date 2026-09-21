# Later owner setup

This is the operator guide for installing the private reading library. It records the intended account and signing boundaries; it does not claim that an Apple Developer membership, CloudKit container, entitlement, or physical device setup has been completed.

## Read a saved link

1. Select a link. Later prepares a reading copy and keeps it on this device.
2. Use **Open original** for the full website. X posts show a separate live embed.
3. Choose **Mark read** or **Dismiss** when ready. Viewing alone leaves it unread.
4. Use **Refresh** for an updated copy. Failed refreshes keep the previous copy.

Saved article text and successfully cached images work offline. X embeds need a
connection. Large or unavailable images are omitted. Some
sites require login or block retrieval; use Open original when Later explains
that a reading copy is unavailable. Retry failures after the short retry delay.
A saved copy older than seven days is labeled stale; Refresh updates it.

The owner confirmed collection works after selecting the phone-number
self-conversation. Keep that selection; updating Later does not require setup
again. No phone number is recorded in this guide.

## Organize with categories

1. On Mac, choose **Manage categories** in the sidebar below Unread and History, then **New category**. On iPhone, use **⋯ → Manage categories**. Enter a name; color is optional.
2. Open a saved link and choose **Categories**. Select one or more categories.
3. On Mac, choose a row in the sidebar’s **Categories** section. On iPhone, use the category filter above the list. **Uncategorized** finds unassigned links; **All links** clears the category filter.
4. Switch between **Unread** and **History** with the same category filter.

Use Manage categories to rename or delete. Deleting keeps every saved link.
Read, Dismiss, Undo, Restore and resends keep URL assignments. Changes save
locally while offline and enter the existing private iCloud pending queue when
Cloud mode is configured. Content bodies stay on each device.

Upgrade both devices before syncing categories. This build atomically upgrades
the library envelope from version 1 to 2; older apps refuse that store. Back up
the whole library directory while the collector is stopped before downgrading.
Do not edit the version number or remove pending events to use an older app.
For simultaneous edits, the deterministic event order chooses the name and
assignment. Deletion permanently retires the category ID; recreating its name
makes a new category and does not restore old assignments.

## Recover the content cache

Quit Later and stop its collector before making a backup or removing a cache.
Keep the full library directory, including SQLite WAL/SHM files, for backups.
Each account's `*.content.sqlite3` database holds disposable reading copies.
Removing that cache while stopped causes the next selection to fetch again.
Keep `library.sqlite3`, account databases, and account-selection metadata.
Caches keep up to 200 copies or 50 MiB, evicting the oldest copies first.
Interrupted downloads show Retry after restart; reading decisions stay intact.

## If Collect now leaves the library empty

1. Choose **⋯ → Collect now** and read the status footer across the bottom of the window.
2. **No messages:** verify the selected conversation matches the exact phone
   number or email you use in Messages. Import previous month only when the
   links are older than the displayed range.
3. **Messages, but 0 sent by you:** the scan saw received copies only. Verify
   the selected self-conversation, then send it one fresh link in Messages.
4. **Sent messages, but 0 links found / not fully decoded:** report the counts
   and status text for adapter diagnosis. You do not need to share message
   bodies or grant an agent Messages access. “Not fully decoded” means the last
   scan already tried an encoded body or link-preview payload and failed. These
   messages retry at startup, every five awake minutes, after wake, and on
   Collect now; unsupported formats may remain unresolved across retries.

A successful scan reports what it found even when it adds no links. Existing
links can remain in History; replay does not mark them unread. An explicit
collection error stays in the status until a successful retry.

## Keep the two Apple Accounts separate

Use a separate Apple Account for Apple Developer membership, signing certificates, provisioning, and developer administration. Keep the existing personal Apple Account signed in to Messages and iCloud on the Mac and iPhone. The app's private CloudKit data follows the runtime iCloud account on the devices; signing credentials do not grant access to Messages or to that private data.

There is no purchase to record yet. A free Personal Team is suitable for local development, but its development-signed iPhone installation is short-lived (Apple specifies seven days for a Personal Team provisioning profile) and it does not provide the paid Developer Program capabilities required for this private CloudKit design. Enroll the separate account in the paid Apple Developer Program before enabling the signed cloud path. Verify current Apple terms and pricing at [Apple Developer Program enrollment](https://developer.apple.com/programs/enroll/) before purchasing.

Keep two operational modes distinct:

- **Local debug/demo:** build and run the local store with `--demo` or `--ui-testing`. It needs no CloudKit container, paid membership, Messages permission, or personal data. Demo data is synthetic and must never be promoted.
- **Signed cloud:** use the paid developer team, the production bundle identifiers and container below, the device's personal iCloud account, and the Mac collector. CloudKit schema, entitlements, signing, and the explicit conversation selection must be configured before this mode is useful.

## Planned identifiers and CloudKit boundary

Create and verify these identifiers in Certificates, Identifiers & Profiles for the checked-in project:

| Target | App ID |
| --- | --- |
| Mac app | `com.sethkvam.Later` |
| iPhone app | `com.sethkvam.Later.phone` |
| Collector/helper | `com.sethkvam.Later.collector` |

Enable the shared iCloud container `iCloud.com.sethkvam.Later` for the app targets that synchronize. The implemented sync path uses each owner's **private** CloudKit database and a custom per-account zone. The record type is `ReadingEvent`; its `payload` field contains the immutable `ReadingEvent` encoded in a CloudKit `Bytes` field; raw Messages text and accompanying notes never enter CloudKit. CloudKit's private database is account-specific, and custom zones must be created in that private database before records can be written ([private database](https://developer.apple.com/documentation/cloudkit/ckcontainer/privateclouddatabase), [custom zones](https://developer.apple.com/documentation/cloudkit/ckrecordzone)).

Use the Development environment for this direct-Xcode setup. Do not deploy a production schema for the initial delivery. First verify the real signed sync path with synthetic data on both devices.

## Choose the signed configuration

Open `apps/ReadingList/ReadingList.xcodeproj`. In each app scheme, edit Run to
use the **Cloud** build configuration, which supplies
`READING_CLOUD_CONTAINER=iCloud.com.sethkvam.Later` and
`Config/Cloud.entitlements`. Select the paid team for LaterPhone, LaterMac,
and ReadingCollector. Keep the same container on the collector and phone; the
Mac window does not run its own sync engine. Confirm the embedded helper is
signed with its own identifier and CloudKit entitlement. If the identifiers
are unavailable, replace them together in the generator and regenerate before
provisioning. Do not grant Xcode account access to an agent.

The Debug/Release configurations have no CloudKit entitlements. Their real local
library stays separate and is not migrated into Cloud automatically. For the first
personal import, use Cloud from the start after the synthetic cloud checks.
Re-select the source conversation in Cloud; the initial two weeks are collected
again under stable account identities.

CloudKit Console in the developer team should show `ReadingEvent` with `payload`
of type Bytes in **Development / Private Database** after the first signed
synthetic write. There are no public database writes, indexes, subscriptions, or
server deployment needed. Phone sync runs while foreground; refresh/reopen it
for eventual delivery. This build does not promise background push delivery.

Before granting Messages access, add `--cloud-fixture` to the **LaterPhone**
scheme's Run arguments in the **Cloud** configuration. Remove `--demo` if present.
Run on the paired phone while signed into the personal iCloud account. This
explicit action inserts one deterministic `https://example.com/later-cloud-verification`
occurrence through the real outbox. It opens no Messages source and copies no demo
data. Launch the signed Cloud Mac app using the same runtime account, and wait
for the item to appear. Mark it read on the phone, restore it on Mac, and verify
convergence after offline/relaunch cycles. Remove `--cloud-fixture` after this
check; replaying it preserves decisions. The synthetic item can remain in History.
Only then grant the collector permission and choose the real self-conversation.

## Pair the iPhone and install from Xcode

1. Sign into Xcode with the separate developer Apple Account and select the paid team once available. Turn on automatic signing only for the intended targets and check that each target resolves to the exact App ID above.
2. Connect the iPhone to the Mac, unlock it, and accept the trust prompt. In Xcode, open **Window > Devices and Simulators**, select the phone, and use it as the run destination. Apple documents automatic device registration and the registered-device installation flow in [Distributing your app to registered devices](https://developer.apple.com/documentation/xcode/distributing-your-app-to-registered-devices).
3. On the iPhone, enable **Settings > Privacy & Security > Developer Mode**, restart, then confirm Enable and enter the passcode. Developer Mode is required for Xcode-installed development builds ([Enabling Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)).
4. Run the phone target from Xcode. Install the Mac app in `/Applications` only after its signed bundle and embedded collector are the build artifacts you intend to operate.

Do not treat a successful simulator launch as device, signing, Messages, or CloudKit proof. No physical-device validation has been performed by this repository work.

## Record signing and profile expiry

After each signed install, keep a local operator record of the actual profile expiry and signing identity. Run these commands from the exported app bundle or an unpacked `.ipa` (replace paths with the exact artifact):

```sh
APP=/Applications/LaterMac.app
codesign -dvvv --verbose=4 "$APP" 2>&1 | tee /tmp/later-codesign.txt
security find-identity -v -p codesigning
security cms -D -i "$APP/Contents/embedded.provisionprofile" > /tmp/later-profile.plist
/usr/libexec/PlistBuddy -c 'Print :ExpirationDate' /tmp/later-profile.plist
/usr/libexec/PlistBuddy -c 'Print :Name' /tmp/later-profile.plist
```

For an iOS app, inspect `Payload/LaterPhone.app/embedded.mobileprovision` instead:

```sh
security cms -D -i Payload/LaterPhone.app/embedded.mobileprovision > /tmp/later-phone-profile.plist
/usr/libexec/PlistBuddy -c 'Print :ExpirationDate' /tmp/later-phone-profile.plist
/usr/libexec/PlistBuddy -c 'Print :Entitlements:application-identifier' /tmp/later-phone-profile.plist
```

The exact embedded profile filename and app bundle name must come from the produced artifact; do not infer an expiry interval from memory. Confirm the certificate team, designated requirement, entitlements, and bundle identifier in the `codesign` output. Treat `/tmp` output as sensitive and remove it after the operator record is written.

## Register the Mac collector

The collector is a bundled helper registered with `SMAppService` as a Launch Agent. Registration must happen through the app's explicit owner action and should report the returned status or error. Apple documents `SMAppService` registration and the user approval boundary in [SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice).

The expected local install shape is a signed app in `/Applications` containing the collector helper and its Launch Agent property list. The helper must retain the repository's mode-`0700` Application Support directory and mode-`0600` Unix socket ownership rules. If the collector needs Full Disk Access to read the Messages database, the owner must add the installed signed app/helper in **System Settings > Privacy & Security > Full Disk Access**. The app must explain that this grants local read access to the selected Messages source and must never silently select a conversation.

In the Mac UI, use **Set up collection**, then the explicit **Load conversations** action, select the exact self-conversation from metadata-only choices, and enable background collection. The phone setup screen only describes that the owning Mac performs collection; it must not ask the phone to read Messages.

## Recovery and stop conditions

If signing, CloudKit account status, profile expiry, or collector registration is unclear, stay in local debug/demo mode. Do not enter personal Messages paths, create a CloudKit production schema, or claim synchronization until you have run the target-specific live checks and recorded evidence. A failed or ambiguous CloudKit write must remain pending for retry; do not delete local reading history to recover.

The owner confirmed live Mac collection on 2026-09-19 after selecting the phone-number self-conversation. Preserve that selection. CloudKit deployment, paid signing and physical-device verification remain owner steps.

## Official references

- [Apple Developer Program enrollment](https://developer.apple.com/programs/enroll/)
- [Personal Team limits and seven-day profiles](https://developer.apple.com/help/account/basics/about-your-developer-account)
- [Distributing your app to registered devices](https://developer.apple.com/documentation/xcode/distributing-your-app-to-registered-devices)
- [Enabling Developer Mode on a device](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)
- [SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice)
- [CKContainer privateCloudDatabase](https://developer.apple.com/documentation/cloudkit/ckcontainer/privateclouddatabase)
- [CKRecordZone custom zones](https://developer.apple.com/documentation/cloudkit/ckrecordzone)

## Live acceptance checklist (owner only)

- [ ] Record membership/team, bundle IDs, container/environment, certificate and
      actual embedded profile expiration for each installed app/helper.
- [ ] With both personal devices on the same runtime iCloud account, prove private
      sync using synthetic URLs first. Make phone decisions offline, relaunch,
      reconnect, and verify convergence in both delivery orders.
- [ ] Sign out/account-switch during pending work; old queues stay isolated and
      old cache becomes read-only. Return to the original account to recover it.
- [ ] Grant the installed collector Full Disk Access yourself. Do not grant Codex,
      the agent shell, or a development Terminal access to Messages. Load only
      conversation metadata through the app and select your exact self chat.
- [ ] Verify plain and rich links, multiple links, a real resend, sent/received
      mirrors, a two-week initial import, and an older-month import. Unknown
      body formats must remain visible as decoding retries.
- [ ] Enable the background item, close the Mac window, self-text a synthetic URL,
      wait roughly five awake minutes, reopen, and verify it appeared. Repeat
      across sleep/wake and login. This verifies permission attribution too.
- [ ] Confirm Open preserves unread, Read/Dismiss recover through History/Undo,
      and title failures retain the URL. Inspect large text and VoiceOver on the
      real phone. Record results before calling the app daily-use ready.

To stop live collection, disable Later in System Settings > General > Login Items
& Extensions, quit the collector, and revoke its Full Disk Access. Keep the account
store directory and SQLite WAL/SHM files together; do not delete queues to resolve
a pending operation. Back up the whole library directory while the collector is
stopped. Reinstalling a signed app does not require deleting its library. Renew a
build before its recorded profile/certificate expiration through Xcode.

## Non-link text upgrade

Stop and relaunch Later and its embedded collector together when installing the v3 store build. Back up the account-owned store before a personal upgrade. The next collection backfills non-link lines within the current configured window from the same selected conversation. Existing links, categories and decisions are preserved. No source reselection or broader Messages access is needed.

Texts remain on the Mac; iPhone shows an explanatory empty text section outside demo mode. Review [local behavior and owner checks](TEXT-COLLECTION.md) and [the exact unapproved CloudKit payload](TEXT-SYNC-PROPOSAL.md) before any text-sync expansion. Do not reuse personal text as evidence or fixtures.

## Collector unavailable in a local build

Ad-hoc signing (`CODE_SIGN_IDENTITY=-`) is for the direct local helper path.
It is not a reliable SMAppService login-install identity. On the observed macOS
27 host, the enabled job repeatedly failed with `EX_CONFIG`, and re-registration
exposed `OS_REASON_CODESIGNING / Launch Constraint Violation` before the collector
could open its socket. Apple advises signing app and helper with the same
Apple-issued identity: [Service Management signing guidance](https://developer.apple.com/forums/thread/799910).

Later now checks its signing team. If an ad-hoc build finds its own unusable
registered helper while the socket is unreachable, it unregisters that job and
starts the embedded collector directly. The Enable Background action explains
the signing requirement instead of creating another failing registration. Open
Later after login to start collection in this local mode. Signed builds retain
SMAppService and a once-per-launch registration repair for an unreachable helper.
All startup waits check a real protocol response, not just socket-file existence.

After replacing an ad-hoc build, macOS may require you to re-enable or re-add the
installed Later app/collector in **System Settings > Privacy & Security > Full
Disk Access**. Then quit/reopen Later and use Collect now. Keep the existing
conversation selection. Grant this access to Later, never to Codex or its shell.

For a synthetic real-client startup check, including a stale socket:

```sh
python3 apps/ReadingList/scripts/mac-startup-smoke.py ~/Applications/LaterMac.app
```

## Configure summary titles

After installing this build, open **Later → Settings → Summaries** on the Mac.
Choose a supported model, enter the monthly USD budget, and choose **Save model and
budget**. Defaults are `gpt-5.6-luna`, reasoning off, standard processing, and $1.
Paste a funded OpenAI project's API key into the secure field and choose **Save API
key**. The collector keeps it in this Mac's non-synchronizing Keychain. Never put
the key in a command-line argument, Git, iCloud, or a support report.

Activation starts the initial pass over already saved public content, including
History, within the same allowance as new downloads and regeneration. The source
title stays visible while waiting. Existing summary titles remain stable when you
change models. Pause summaries or set a zero budget to stop new requests; in-flight
requests still finish. Increasing the budget or the next calendar month permits
queued work. Missing credentials pause generation while reading continues.

If Settings reports **Summaries stopped**, correct the displayed API issue and
choose **Retry failed titles**. HTTP 429 billing/quota errors require checking the
API project's credits and spending limits; changing key permissions does not
resolve a funding limit. Confirmed pre-generation rejections cost zero. Earlier
unknown charges retain their reservations, including when you retry.

Use **Edit title** in a link's reader for your own wording. **Regenerate title**
requests a replacement on the Mac, preserving the current usable title until it
succeeds. iPhone queues these actions through private iCloud; a saved Mac copy is
needed for generation. The reader retains the source title, and private text items
keep their original wording. These actions never mark anything read.

Usage shows Later's local estimates, held reservations, token counts, successful
summaries, failed attempts, model breakdown, prior months, and next reset. Uncertain
charges remain reserved across restarts and months; missing usage is never treated
as free. This allowance covers Later requests on this Mac, not the whole API account.
Keep provider billing controls separate. Rates may change at the provider.

Upgrade both clients before syncing summary events. This version migrates the
library envelope to version 4; stop the collector and back up the whole library
before downgrading. Keep the separate `LaterSummaries/usage.sqlite3` database with
its WAL/SHM files in a stopped backup, so request reservations survive recovery.
Do not delete the ledger to reset a budget. Details: [summary contract](SUMMARY-CONTRACT.md).
