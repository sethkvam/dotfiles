# ReadingList architecture at extraction

Historical snapshot from dotfiles commit `ed59200e16c80948578870bfbbb6cd206796c687`,
`_docs/architecture/system-overview.md`, immediately before Later's standalone extraction.
The diagram below preserves the original ReadingList section verbatim. Its
paths, capabilities, and validation limits describe that revision.

This section was outside `apps/ReadingList` and was omitted from the extraction.
Later already retains its ingestion design diagram and ADRs. A maintained system
overview belongs in Later and should be derived from its current `mac/`,
`phone/`, `shared/`, `analytics/`, `web/`, and `scripts/` sources before this
historical diagram is used as current guidance.

```mermaid
flowchart TD
    %% source[apps_ReadingList_generate_project_py]: apps/ReadingList/generate-project.py
    %% source[apps_ReadingList_scripts_build_sh]: apps/ReadingList/scripts/build.sh
    %% source[apps_ReadingList_Config_collector_plist]: apps/ReadingList/Config/com.sethkvam.Later.collector.plist
    %% source[apps_ReadingList_Config_Cloud_entitlements]: apps/ReadingList/Config/Cloud.entitlements
    %% source[apps_ReadingList_docs_OWNER_SETUP_md]: apps/ReadingList/docs/OWNER-SETUP.md
    apps_ReadingList_generate_project_py["ReadingList native source + project generator"] -->|manual generation| readingXcode["Xcode native build"]
    apps_ReadingList_scripts_build_sh["ReadingList build and fixture checks"] -->|local validation| readingXcode
    %% source[apps_ReadingList_scripts_update_mac_sh]: apps/ReadingList/scripts/update-mac.sh
    apps_ReadingList_scripts_update_mac_sh["Manual Mac update script"] -->|build and verify| readingXcode
    apps_ReadingList_scripts_update_mac_sh -->|install without backup and reopen| readingMac
    %% source[apps_ReadingList_scripts_mac_startup_smoke_py]: apps/ReadingList/scripts/mac-startup-smoke.py
    apps_ReadingList_scripts_mac_startup_smoke_py["Synthetic Mac startup check"] -->|stale socket recovery| readingMac
    apps_ReadingList_Config_collector_plist["Bundled collector LaunchAgent"] -->|owner registers| readingMac["Later Mac app + one collector writer"]
    readingXcode -->|local installation| readingMac
    readingXcode -->|simulator or owner device install| readingPhone["Later iPhone app"]
    apps_ReadingList_Config_Cloud_entitlements["Private CloudKit entitlements"] -->|signed Cloud configuration| readingXcode
    apps_ReadingList_docs_OWNER_SETUP_md["Reading setup runbook"] -->|owner permission and exact selection; owner confirmed| readingMessages["Selected Mac self-conversation"]
    readingMac -->|read-only OS-dependent adapter| readingMessages
    readingMac -->|derived events; live unverified| readingPrivateCloud["Owner private CloudKit database"]
    readingPhone -->|derived events; live unverified| readingPrivateCloud
    %% source[apps_ReadingList_Core_LocalTexts_swift]: apps/ReadingList/Core/LocalTexts.swift
    apps_ReadingList_Core_LocalTexts_swift["Local text records and decisions"] -->|same collector transaction| readingLocalTexts["Device-local texts and notes; sync unapproved"]
    readingMac -->|selected non-link lines and manual items| readingLocalTexts
    %% source[readingLocalTexts]: apps/ReadingList/Core/ManualItems.swift
    readingPhone -->|manually authored texts and notes| readingLocalTexts

    %% source[apps_ReadingList_Core_ContentCache_swift]: apps/ReadingList/Core/ContentCache.swift
    %% source[apps_ReadingList_Content_ContentFetcher_swift]: apps/ReadingList/Content/ContentFetcher.swift
    apps_ReadingList_Core_ContentCache_swift["Account-local content cache"] -->|collector or phone owns| readingContentCache["Device-local saved reading copies"]
    apps_ReadingList_Content_ContentFetcher_swift["Bundled bounded reader extraction"] -->|download or refresh| readingPublicWeb["Public original sites"]
    readingMac -->|local content requests| readingContentCache
    readingPhone -->|local content requests| readingContentCache
    %% source[apps_ReadingList_analytics_refresh_py]: apps/ReadingList/analytics/refresh.py
    %% source[apps_ReadingList_analytics_links_sqlite3]: apps/ReadingList/analytics/schema.sql
    %% source[readingLibraryStore]: apps/ReadingList/Core/LibraryStore.swift
    apps_ReadingList_analytics_refresh_py["Manual link analytics copy"] -->|read-only snapshots| readingLibraryStore["Device-local library SQLite"]
    apps_ReadingList_analytics_refresh_py -->|read-only snapshot| readingContentCache
    apps_ReadingList_analytics_refresh_py -->|transactional refresh| apps_ReadingList_analytics_links_sqlite3["Local analytics SQLite; ignored by Git"]
    %% source[apps_ReadingList_analytics_enrich_x_py]: apps/ReadingList/analytics/enrich_x.py
    apps_ReadingList_analytics_enrich_x_py["Manual bounded enrichment batches"] -->|bounded read; paid credits| readingXAPI["Official X API"]
    apps_ReadingList_analytics_enrich_x_py -->|evidence and verified fields| apps_ReadingList_analytics_links_sqlite3
    %% source[apps_ReadingList_Content_SummaryProvider_swift]: apps/ReadingList/Content/SummaryProvider.swift
    %% source[apps_ReadingList_Core_SummaryLedger_swift]: apps/ReadingList/Core/SummaryLedger.swift
    %% source[apps_ReadingList_Core_SummaryCredential_swift]: apps/ReadingList/Core/SummaryCredential.swift
    %% source[apps_ReadingList_Tests_SummaryTests_swift]: apps/ReadingList/Tests/SummaryTests.swift
    apps_ReadingList_Content_SummaryProvider_swift["Bounded public summary requests"] -->|collector only; API billing required| readingOpenAI["OpenAI Responses API"]
    %% source[apps_ReadingList_UI_XEmbedView_swift]: apps/ReadingList/UI/XEmbedView.swift
    apps_ReadingList_UI_XEmbedView_swift["Separate live X post view"] -->|on view or live reload| readingPublicX["Official X embed service"]
    apps_ReadingList_Core_SummaryLedger_swift["Versioned API rates and durable reservations"] -->|local transactions| readingSummaryLedger["Mac summary settings and usage SQLite"]
    apps_ReadingList_Core_SummaryCredential_swift["Collector credential storage"] -->|non-synchronizing secret| readingSummaryKeychain["Mac Keychain"]
    readingMac -->|summary requests and accounting| readingSummaryLedger
    readingMac -->|secure API access| readingSummaryKeychain
    apps_ReadingList_Tests_SummaryTests_swift["Synthetic summary and accounting checks"] -->|local validation| readingXcode
```

Original scope statement:

| Area | Source of truth | What the diagram claims |
| --- | --- | --- |
| Native reading library | `apps/ReadingList/**`, `docs/adr/0005-occurrence-events-and-single-writer-reading.md` | Native Mac/iPhone app and bundled one-writer collector have synthetic/native validation. Debug demo stays local. Owner confirms selected-conversation collection. Signed private cloud, background registration, and physical iPhone proof remain owner checks. Content caches stay on each device. |

See the [archive and cleanup audit](README.md) for source-preservation and
remaining local-state checks.
