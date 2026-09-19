# Reader and categories integration contract — 2026-09-19

Lead owns Core, Runtime, Sync integration, project/configuration, migration and final delivery.
Extractor agent exclusively owns Content/ and Tests/ContentExtractionTests.swift.
UI agent exclusively owns UI/ and UITests/ once assigned. No agent generates projects,
commits, changes schemes or delegates further.

Core/ContentModels.swift is the shared content wire contract. Snapshot.body is sanitized
HTML for articles; tweet snapshots hold only the exact URL as an embed reference.
ContentFetching: Sendable, func fetch(url: String) async throws -> ContentSnapshot.
DefaultContentFetcher implements it. ContentError provides safe LocalizedError text and
an isUnavailable Bool. Extractor may define these in Content/.

The lead implements account-scoped SQLite content rows outside the event envelope.
The service accepts content/get/refresh requests for saved exact URLs only, returns
ContentReply under ServiceReply.content, and starts bounded background jobs. Ordinary
snapshots never contain content. No network work blocks actor/library transactions.
Selection polls content while loading, immediately displays cached content, guards
account + URL + selection generation, never alters decisions. Refresh failure keeps cache.

UI reads model.content: ContentReply?, model.contentURL: String?, and invokes
await model.loadContent(for: item, refresh: Bool = false); model.clearContent() on dismissal.
UI uses a script-disabled article WKWebView and a separate nonpersistent official X
embed WebView. Renderer navigations deliberately open original links externally.
Tweet embed output must be labeled live and never counted as offline cached article.

Content stage commits before categories. Category design and schema versioning will be
specified after content integration. All fixtures synthetic, all UI launches use explicit
--demo --ui-testing --root short isolated paths. No personal Messages access.
