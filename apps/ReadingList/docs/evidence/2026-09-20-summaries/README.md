# Summary title UI evidence — September 20, 2026

All screens contain synthetic demo data. The Mac build ran directly from
`/tmp/reading-build/Build/Products/Debug/LaterMac.app` with
`--demo --root /tmp/later-summary-ui-2D761E72`. The installed app was not replaced.
No API key was entered, read, or removed; no OpenAI request or CloudKit sync ran.

## Mac interactions

Native desktop accessibility and screenshots verified these interactions between
13:46 and 13:54 PDT (approximately eight minutes, including simulator setup):

- Edit title replaced the list title with “A deliberately quieter online reading
  habit”; the reader retained “A quieter corner of the internet.”
- Regenerate title displayed its confirmation and preserved the usable owner
  wording while no saved copy was available. Four links remained unread.
- Settings opened with the Luna model and $1 monthly budget. The dropdown exposed
  Luna, Terra, and Sol. Saving Terra and $2.50 updated the remaining allowance.
- Pause changed the status and action to “Summaries paused” / “Resume summaries.”
  Resume restored the missing-key setup status.
- The credential empty state displayed “No API key configured” with disabled save
  and remove actions. Usage displayed zero estimated/reserved cost and attempts,
  a $2.50 remaining budget, and the October 1 local reset date.
- Quitting and relaunching preserved the edited title, Terra model, and $2.50
  budget. Synthetic private texts had no title generation or editing controls.

Screenshots: `mac-owner-title.png`, `mac-settings.png`, `mac-paused.png`,
`mac-usage.png`, and `mac-private-text.png`. Matching `-ax.txt` files record the
accessibility tree or changes from the preceding captured state.

The initial Mac usage accessibility tree combined several totals under one
label. After the implementation added explicit metric accessibility labels and
values, a focused native recheck confirmed separately exposed estimated cost,
reserved cost, remaining budget, reset date, and successful/failed counts.
The corrected build completed in **6.68 seconds**.

### Nonzero accounting and accessibility recheck

With the isolated collector stopped and its file lock held, five synthetic
metadata-only attempts were inserted into this root's `summaries/usage.sqlite3`.
No source text, URLs, notes, or API keys were included. The fixture contained a
current Luna success, a priced Terra failure, an unresolved Luna attempt, an
August Sol success, and an unresolved August Terra attempt. This was a rendering
fixture inserted directly into the local database, not provider billing evidence.

After restarting the rebuilt demo, native UI inspection confirmed:

- Current estimated cost **$0.002698**, total unresolved reservation **$0.030000**,
  and remaining budget **$2.467302** from the configured $2.50 allowance.
- **1 successful summary / 2 failed attempts** and **3,000 input / 600 cached /
  200 cache-write / 150 output tokens**.
- A visible unresolved-usage explanation and a reservation that includes the
  prior month's $0.020000 unresolved amount.
- Expanded Luna and Terra model totals, and August totals of **$0.020400**
  estimated cost, **$0.020000** unresolved reserve, and **1 / 1** success/failure.
- Every top-level metric and success/failure row exposed its own accessibility
  label and value. No text overlap or clipped totals were observed.

Evidence: `mac-usage-nonzero.png`, `mac-usage-history.png`, and the full corrected
accessibility tree in `mac-usage-history-ax.txt`. The follow-up took approximately
three minutes. The demo app and its isolated collector were stopped afterward.

## iPhone simulator

Created a separate iPhone 17 / iOS 27 simulator named
`Later-Summary-UI-2D761E72` (`556A7BBF-73AE-4145-ADA9-564FE6439801`), installed only
there, and ran one focused XCTest UI test using a fresh synthetic root.
Existing simulator apps and devices were not changed.

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project apps/ReadingList/ReadingList.xcodeproj -scheme LaterPhone \
  -configuration Debug \
  -destination 'platform=iOS Simulator,id=556A7BBF-73AE-4145-ADA9-564FE6439801' \
  -derivedDataPath /tmp/reading-phone-build \
  -resultBundlePath /tmp/reading-phone-summary-ui-2D761E72-v3.xcresult \
  -only-testing:LaterPhoneUITests/LibraryUITests/testSummaryTitleEditingPreservesSourceAndUnreadDecision \
  CODE_SIGNING_ALLOWED=NO test
```

Passed: one test, zero failures, **29.808 seconds**; test-session elapsed time
**33.886 seconds**. Log: `/tmp/reading-phone-summary-ui-2D761E72-v3.log`.
The simulator was shut down afterward.

The test verifies exact owner wording in the editor, its saved list title,
preservation of the original reader heading, the regeneration confirmation,
continued unread state, and absence of summary actions on private texts.
Screenshots were inspected after the run: `reader-summary-title-editor-iphone.png`,
`reader-summary-edited-list-iphone.png`,
`reader-summary-regenerate-confirmation-iphone.png`, and
`reader-summary-private-text-iphone.png`.

An initial test used a generic element and merely checked that the list contained
the new wording. Screenshot review showed it had prepended text. The final test
targets the runtime's TextField type, selects all, and asserts the exact edited
value. This corrected test automation; no app implementation was changed here.

## Evidence boundary

This is agent-driven native Mac and iPhone simulator evidence. Live API generation,
native secure-field credential submission, private-iCloud delivery, physical devices, and a human
VoiceOver session remain separate checks. Empty and synthetic nonzero,
historical, and unresolved accounting rendering were inspected; accounting
correctness is covered separately by the ledger tests.

A subsequent collector-only smoke verified actual Keychain save/read/remove using
a synthetic noncredential in another isolated, paused demo root. The test item
was removed and no API call ran; see [the validation record](../../VALIDATION.md).
