import Foundation
import Testing
@testable import ReadingCore

@Suite("Local content cache — synthetic fixtures only")
struct ContentCacheTests {
    @Test("Demo reader Download now reaches a saved copy", .timeLimit(.minutes(1)))
    func demoDownloadNow() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("later-demo-download-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let service = ReadingService(options: LaunchOptions(arguments: ["--demo", "--root", root.path]),
            enrichMetadata: false)
        let library = await service.handle(ServiceRequest(command: "snapshot"))
        let url = try #require(library.items.first(where: { !$0.isText })?.url)
        let started = await service.handle(ServiceRequest(command: "downloadContent", expectedAccountID: "demo", url: url))
        #expect(started.error == nil)
        #expect(started.content?.fetch?.status == .loading)
        for _ in 0..<100 {
            let reply = await service.handle(ServiceRequest(command: "content", expectedAccountID: "demo", url: url))
            if reply.content?.fetch?.status == .ready {
                #expect(reply.content?.snapshot?.body.contains("synthetic article is saved") == true)
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("Demo download never reached a saved copy")
    }
    @Test("Interrupted refresh preserves the saved article and recovers after reopening")
    func interruptedRefresh() throws {
        let fixture = try ContentFixture()
        defer { fixture.remove() }
        let article = fixture.article()
        do {
            let cache = try fixture.cache()
            try cache.save(ContentReply(accountID: "local", url: article.url, snapshot: article,
                fetch: ContentFetch(url: article.url, status: .loading, attempts: 2)))
            try cache.save(ContentReply(accountID: "local", url: fixture.secondURL,
                fetch: ContentFetch(url: fixture.secondURL, status: .loading, attempts: 1)))
        }
        let recovered = try fixture.cache()
        let saved = try recovered.read(url: article.url)
        #expect(saved.snapshot == article)
        #expect(saved.fetch?.status == .queued)
        #expect(saved.fetch?.attempts == 2)
        #expect(saved.fetch?.retryAt == nil)
        #expect(saved.fetch?.message?.contains("interrupted") == true)
        let empty = try recovered.read(url: fixture.secondURL)
        #expect(empty.snapshot == nil)
        #expect(empty.fetch?.status == .queued)
    }

    @Test("Account, exact URL and body bounds reject writes without altering saved content")
    func isolationAndBounds() throws {
        let fixture = try ContentFixture()
        defer { fixture.remove() }
        let cache = try fixture.cache()
        let original = fixture.ready()
        try cache.save(original)
        #expect(throws: LibraryError.self) { try ContentCache(url: fixture.cacheURL, accountID: "other") }
        var wrongAccount = original
        wrongAccount.accountID = "other"
        #expect(throws: LibraryError.self) { try cache.save(wrongAccount) }
        var wrongURL = original
        wrongURL.snapshot?.url = fixture.secondURL
        #expect(throws: LibraryError.self) { try cache.save(wrongURL) }
        var tooLarge = original
        tooLarge.snapshot?.body = String(repeating: "x", count: ContentCache.bodyLimit + 1)
        #expect(throws: LibraryError.self) { try cache.save(tooLarge) }
        #expect(try cache.read(url: fixture.url) == original)
        #expect(try cache.read(url: fixture.secondURL).snapshot == nil)
        #expect(try fixture.store.snapshot() == fixture.initialState)
    }

    @Test("Content creation and replacement preserve every populated library field")
    func populatedStorePreserved() throws {
        let fixture = try ContentFixture()
        defer { fixture.remove() }
        do {
            let cache = try fixture.cache()
            try cache.save(fixture.ready())
            var updated = fixture.ready()
            updated.snapshot?.title = "Updated synthetic article"
            updated.snapshot?.body = "<p>Replacement saved article.</p>"
            try cache.save(updated)
            #expect(try cache.read(url: fixture.url) == updated)
        }
        let reopened = try LibraryStore(url: fixture.store.url, accountID: "local")
        // Includes receipt, conversation, checkpoint, outbox, cloud token, device clock and decisions.
        #expect(try reopened.snapshot() == fixture.initialState)
        let attributes = try FileManager.default.attributesOfItem(atPath: fixture.cacheURL.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        #expect(fixture.cacheURL != fixture.store.url)
    }

    @Test("Aged saved content remains ready")
    func agedArticle() throws {
        let fixture = try ContentFixture()
        defer { fixture.remove() }
        let cache = try fixture.cache()
        let original = fixture.ready()
        try cache.save(original)
        let aged = try cache.read(url: fixture.url, now: original.snapshot!.fetchedAt.addingTimeInterval(8 * 86400))
        #expect(aged.fetch?.status == .ready)
        #expect(aged.snapshot == original.snapshot)
    }

    @Test("All saved copies remain until explicit removal")
    func boundedRows() throws {
        let fixture = try ContentFixture()
        defer { fixture.remove() }
        let cache = try fixture.cache()
        for index in 0...205 {
            let url = "https://example.test/article?index=\(index)"
            try cache.save(ContentReply(accountID: "local", url: url,
                snapshot: ContentSnapshot(url: url, body: "<p>Synthetic \(index)</p>", extractorVersion: "test-1")))
        }
        var retained = 0
        for index in 0...205 {
            if try cache.read(url: "https://example.test/article?index=\(index)").snapshot != nil { retained += 1 }
        }
        #expect(retained == 206)
        #expect(try fixture.store.snapshot() == fixture.initialState)
    }

    @Test("Only saved exact URLs for the active account can start downloads", .timeLimit(.minutes(1)))
    func savedURLAdmission() async throws {
        let fixture = try ContentFixture()
        defer { fixture.remove() }
        let fetcher = ControlledContentFetcher()
        let service = fixture.service(fetcher)
        for request in [
            ServiceRequest(command: "content", expectedAccountID: "other", url: fixture.url),
            ServiceRequest(command: "content", url: fixture.url),
            ServiceRequest(command: "refreshContent", expectedAccountID: "local", url: "https://example.test/unsaved"),
            ServiceRequest(command: "content", expectedAccountID: "local", url: "https://example.test/article?edition=3#section")
        ] {
            let reply = await service.handle(request)
            #expect(reply.error != nil)
            #expect(reply.content == nil)
        }
        #expect(await fetcher.requestedURLs().isEmpty)
        let first = await service.handle(fixture.request())
        #expect(first.content?.snapshot == nil)
        #expect(await fetcher.requestedURLs().isEmpty)
        _ = await service.handle(fixture.request(download: true))
        try await fetcher.waitForRequests(1)
        #expect(await fetcher.requestedURLs() == [fixture.url])
        _ = await service.handle(fixture.request(refresh: true))
        #expect(await fetcher.requestedURLs().count == 1)
        await fetcher.complete(url: fixture.url, result: .success(fixture.article()))
        let ready = try await waitForContent(service, request: fixture.request())
        #expect(ready.snapshot?.url == fixture.url)
        // A saved query variant has its own cache entry and request, even on the same host/path.
        let second = await service.handle(fixture.request(url: fixture.secondURL))
        #expect(second.content?.snapshot == nil)
        #expect(await fetcher.requestedURLs().count == 1)
        _ = await service.handle(fixture.request(url: fixture.secondURL, download: true))
        try await fetcher.waitForRequests(2)
        #expect(await fetcher.requestedURLs() == [fixture.url, fixture.secondURL])
        await fetcher.complete(url: fixture.secondURL, result: .success(fixture.article(url: fixture.secondURL)))
        _ = try await waitForContent(service, request: fixture.request(url: fixture.secondURL))
        #expect(try fixture.store.snapshot() == fixture.initialState)
    }

    @Test("Waiting on a download permits decisions and ordinary snapshots contain no article", .timeLimit(.minutes(1)))
    func decisionsDuringDownload() async throws {
        let fixture = try ContentFixture()
        defer { fixture.remove() }
        let fetcher = ControlledContentFetcher()
        let service = fixture.service(fetcher)
        _ = await service.handle(fixture.request(download: true))
        try await fetcher.waitForRequests(1)
        let decision = await service.handle(ServiceRequest(command: "decide", requestID: "during-download",
            expectedAccountID: "local", url: fixture.url, occurrenceID: "first", state: .dismissed))
        #expect(decision.error == nil)
        #expect(decision.eventID == "during-download")
        #expect(decision.items.first(where: { $0.url == fixture.url })?.state == .dismissed)
        #expect(decision.content == nil)
        let beforeCompletion = try fixture.store.snapshot()
        let loading = await service.handle(fixture.request())
        #expect(loading.content?.fetch?.status == .loading)
        await fetcher.complete(url: fixture.url, result: .success(fixture.article()))
        _ = try await waitForContent(service, request: fixture.request())
        let ordinary = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(ordinary.content == nil)
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ordinary)) as? [String: Any]
        #expect(encoded?["content"] == nil)
        #expect(!String(decoding: try JSONEncoder().encode(ordinary), as: UTF8.self).contains("Unique synthetic article body"))
        #expect(try fixture.store.snapshot() == beforeCompletion)
    }

    @Test("A failed refresh keeps the previous article, persists failure and bounds retries", .timeLimit(.minutes(1)))
    func failedRefresh() async throws {
        let fixture = try ContentFixture()
        defer { fixture.remove() }
        let original = fixture.ready()
        try fixture.cache().save(original)
        let fetcher = ControlledContentFetcher()
        let service = fixture.service(fetcher)
        let cached = await service.handle(fixture.request())
        #expect(cached.content == original)
        #expect(await fetcher.requestedURLs().isEmpty)
        let refreshing = await service.handle(fixture.request(refresh: true))
        #expect(refreshing.content?.snapshot == original.snapshot)
        #expect(refreshing.content?.fetch?.status == .loading)
        try await fetcher.waitForRequests(1)
        await fetcher.complete(url: fixture.url, result: .failure(SyntheticDownloadFailure()))
        let failed = try await waitForContent(service, request: fixture.request())
        #expect(failed.snapshot == original.snapshot)
        #expect(failed.fetch?.status == .queued)
        #expect(failed.fetch?.retryAt != nil)
        #expect(failed.fetch?.message?.contains("secret") == false)
        #expect(await fetcher.requestedURLs().count == 1)
        #expect(try fixture.cache().read(url: fixture.url) == failed)
        #expect(try fixture.store.snapshot() == fixture.initialState)
    }

    @Test("A mismatched extraction result becomes a retryable failure without replacing the article", .timeLimit(.minutes(1)))
    func invalidCompletion() async throws {
        let fixture = try ContentFixture()
        defer { fixture.remove() }
        let original = fixture.ready()
        try fixture.cache().save(original)
        let fetcher = ControlledContentFetcher()
        let service = fixture.service(fetcher)
        _ = await service.handle(fixture.request(refresh: true))
        try await fetcher.waitForRequests(1)
        await fetcher.complete(url: fixture.url, result: .success(fixture.article(url: fixture.secondURL)))
        let failed = try await waitForContent(service, request: fixture.request())
        #expect(failed.fetch?.status == .stale)
        #expect(failed.snapshot == original.snapshot)
        #expect(try fixture.store.snapshot() == fixture.initialState)
    }
    @Test("Read and reopen saved content without another website request", .timeLimit(.minutes(1)))
    func savedReopenHasNoFetch() async throws {
        let fixture = try ContentFixture(); defer { fixture.remove() }
        let firstFetcher = ControlledContentFetcher()
        let first = fixture.service(firstFetcher)
        _ = await first.handle(fixture.request(download: true))
        try await firstFetcher.waitForRequests(1)
        await firstFetcher.complete(url: fixture.url, result: .success(fixture.article()))
        _ = try await waitForStatus(first, request: fixture.request(), status: .ready)
        let secondFetcher = ControlledContentFetcher()
        let reopened = fixture.service(secondFetcher)
        for _ in 0..<3 {
            let reply = await reopened.handle(fixture.request())
            #expect(reply.content?.snapshot?.body == fixture.article().body)
        }
        #expect(await secondFetcher.requestedURLs().isEmpty)
        #expect(try fixture.store.snapshot() == fixture.initialState)
    }

    @Test("Bulk intent survives restart, includes History, and deduplicates running URLs", .timeLimit(.minutes(1)))
    func bulkRestartAndDeduplication() async throws {
        let fixture = try ContentFixture(); defer { fixture.remove() }
        let pausedFetcher = ControlledContentFetcher()
        let paused = fixture.service(pausedFetcher, unmetered: false)
        let queued = await paused.handle(ServiceRequest(command: "downloadAll", expectedAccountID: "local"))
        #expect(queued.downloads?.batchTotal == 2)
        #expect(queued.downloads?.queued == 2)
        #expect(await pausedFetcher.requestedURLs().isEmpty)
        let fetcher = ControlledContentFetcher()
        let resumed = fixture.service(fetcher)
        _ = await resumed.handle(ServiceRequest(command: "snapshot"))
        try await fetcher.waitForRequests(2)
        _ = await resumed.handle(ServiceRequest(command: "downloadAll", expectedAccountID: "local"))
        #expect(await fetcher.requestedURLs().count == 2)
        for url in [fixture.url, fixture.secondURL] {
            await fetcher.complete(url: url, result: .success(fixture.article(url: url)))
        }
        _ = try await waitForStatus(resumed, request: fixture.request(), status: .ready)
        _ = try await waitForStatus(resumed, request: fixture.request(url: fixture.secondURL), status: .ready)
        let done = await resumed.handle(ServiceRequest(command: "snapshot"))
        #expect(done.downloads?.saved == 2)
        #expect((done.downloads?.bytes ?? 0) > 0)
        #expect(done.downloads?.batchCompleted == 2)
        #expect(try fixture.store.snapshot() == fixture.initialState)
    }

    @Test("Cancellation persists while a later arrival still downloads", .timeLimit(.minutes(1)))
    func cancelledBatchStaysCancelled() async throws {
        let fixture = try ContentFixture(); defer { fixture.remove() }
        let fetcher = ControlledContentFetcher()
        let service = fixture.service(fetcher)
        _ = await service.handle(ServiceRequest(command: "downloadAll", expectedAccountID: "local"))
        try await fetcher.waitForRequests(2)
        let cancelled = await service.handle(ServiceRequest(command: "cancelDownloads", expectedAccountID: "local"))
        #expect(cancelled.downloads?.batchCancelled == true)
        for url in [fixture.url, fixture.secondURL] {
            await fetcher.complete(url: url, result: .success(fixture.article(url: url)))
        }
        // Keep the actual single writer alive. Opening another actor while this
        // one still owns callbacks races two writers, unlike a process restart.
        // Reopen the cache below to verify the cancellation was persisted.
        _ = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(await fetcher.requestedURLs().count == 2)
        #expect(try fixture.cache().read(url: fixture.url).fetch?.status == .cancelled)
        let newURL = "https://example.test/new-arrival"
        try fixture.store.merge([ReadingEvent(id: "new", url: newURL, kind: .occurrence,
            occurrenceID: "new", occurredAt: Date(timeIntervalSince1970: 12))], enqueue: true)
        let afterArrival = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(afterArrival.error == nil)
        #expect(afterArrival.downloads?.queued == 1)
        try await fetcher.waitForRequests(3)
        #expect(await fetcher.requestedURLs().last == newURL)
        await fetcher.complete(url: newURL, result: .success(fixture.article(url: newURL)))
    }

    @Test("Removed and partial copies survive restart and bulk skips partial saves", .timeLimit(.minutes(1)))
    func removalAndPartial() async throws {
        let fixture = try ContentFixture(); defer { fixture.remove() }
        var partial = fixture.article(url: fixture.secondURL)
        partial.missingMedia = 2
        try fixture.cache().save(ContentReply(accountID: "local", url: fixture.secondURL,
            snapshot: partial, fetch: ContentFetch(url: fixture.secondURL, status: .ready)))
        let service = fixture.service(ControlledContentFetcher())
        _ = await service.handle(ServiceRequest(command: "removeContent", expectedAccountID: "local", url: fixture.url))
        let reopenedFetcher = ControlledContentFetcher()
        let reopened = fixture.service(reopenedFetcher)
        let removed = await reopened.handle(fixture.request())
        #expect(removed.content?.fetch?.status == .removed)
        #expect(await reopenedFetcher.requestedURLs().isEmpty)
        let batch = await reopened.handle(ServiceRequest(command: "downloadAll", expectedAccountID: "local"))
        #expect(batch.downloads?.batchTotal == 1)
        try await reopenedFetcher.waitForRequests(1)
        #expect(await reopenedFetcher.requestedURLs() == [fixture.url])
        #expect((await reopened.handle(fixture.request(url: fixture.secondURL))).content?.snapshot?.missingMedia == 2)
        await reopenedFetcher.complete(url: fixture.url, result: .success(fixture.article()))
        _ = try await waitForStatus(reopened, request: fixture.request(), status: .ready)
        _ = await reopened.handle(fixture.request(url: fixture.secondURL, refresh: true))
        try await reopenedFetcher.waitForRequests(2)
        await reopenedFetcher.complete(url: fixture.secondURL,
            result: .success(fixture.article(url: fixture.secondURL)))
        let refreshed = try await waitForStatus(reopened, request: fixture.request(url: fixture.secondURL), status: .ready)
        #expect((refreshed.snapshot?.missingMedia ?? 0) == 0)
    }

    @Test("Third transient failure stops automatic retries until Retry failed", .timeLimit(.minutes(1)))
    func boundedRetry() async throws {
        let fixture = try ContentFixture(); defer { fixture.remove() }
        try fixture.cache().save(ContentReply(accountID: "local", url: fixture.url,
            fetch: ContentFetch(url: fixture.url, status: .queued, attempts: 2)))
        let fetcher = ControlledContentFetcher()
        let service = fixture.service(fetcher)
        _ = await service.handle(ServiceRequest(command: "snapshot"))
        try await fetcher.waitForRequests(1)
        await fetcher.complete(url: fixture.url, result: .failure(ContentError.network))
        _ = try await waitForStatus(service, request: fixture.request(), status: .failure)
        #expect(try fixture.cache().read(url: fixture.url).fetch?.attempts == 3)
        _ = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(await fetcher.requestedURLs().count == 1)
        _ = await service.handle(ServiceRequest(command: "retryFailed", expectedAccountID: "local"))
        try await fetcher.waitForRequests(2)
        await fetcher.complete(url: fixture.url, result: .success(fixture.article()))
        _ = try await waitForStatus(service, request: fixture.request(), status: .ready)
    }

    @Test("Retry failed waits for unmetered access; cellular bulk requires an explicit choice", .timeLimit(.minutes(1)))
    func cellularBulkChoice() async throws {
        let fixture = try ContentFixture(); defer { fixture.remove() }
        try fixture.cache().save(ContentReply(accountID: "local", url: fixture.url,
            fetch: ContentFetch(url: fixture.url, status: .failure, attempts: 3)))
        try fixture.cache().save(ContentReply(accountID: "local", url: fixture.secondURL,
            snapshot: fixture.article(url: fixture.secondURL),
            fetch: ContentFetch(url: fixture.secondURL, status: .ready)))
        let fetcher = ControlledContentFetcher()
        let service = fixture.service(fetcher, unmetered: false)
        _ = await service.handle(ServiceRequest(command: "retryFailed", expectedAccountID: "local"))
        #expect((await service.handle(fixture.request())).content?.fetch?.status == .queued)
        #expect(await fetcher.requestedURLs().isEmpty)
        _ = await service.handle(ServiceRequest(command: "downloadAll", expectedAccountID: "local", allowsCellular: true))
        try await fetcher.waitForRequests(1)
        #expect(await fetcher.requestedURLs() == [fixture.url])
        await fetcher.complete(url: fixture.url, result: .success(fixture.article()))
        _ = try await waitForStatus(service, request: fixture.request(), status: .ready)
    }

    @Test("Transient retry delay grows between attempts", .timeLimit(.minutes(1)))
    func increasingRetryDelay() async throws {
        let fixture = try ContentFixture(); defer { fixture.remove() }
        let fetcher = ControlledContentFetcher()
        let service = fixture.service(fetcher)
        _ = await service.handle(fixture.request(download: true))
        try await fetcher.waitForRequests(1)
        await fetcher.complete(url: fixture.url, result: .failure(ContentError.network))
        let first = try await waitForStatus(service, request: fixture.request(), status: .queued)
        let firstDelay = try #require(first.fetch?.retryAt).timeIntervalSinceNow
        #expect(first.fetch?.attempts == 1)
        var accelerated = first
        accelerated.fetch?.retryAt = .distantPast
        try fixture.cache().save(accelerated)
        _ = await service.handle(ServiceRequest(command: "snapshot"))
        try await fetcher.waitForRequests(2)
        await fetcher.complete(url: fixture.url, result: .failure(ContentError.network))
        let second = try await waitForStatus(service, request: fixture.request(), status: .queued)
        let secondDelay = try #require(second.fetch?.retryAt).timeIntervalSinceNow
        #expect(second.fetch?.attempts == 2)
        #expect(secondDelay > firstDelay)
    }

    @Test("Manual link queues automatically after the upgrade baseline", .timeLimit(.minutes(1)))
    func manualArrivalQueues() async throws {
        let fixture = try ContentFixture(); defer { fixture.remove() }
        let fetcher = ControlledContentFetcher()
        let service = fixture.service(fetcher)
        _ = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(await fetcher.requestedURLs().isEmpty)
        let added = "https://example.test/manually-added"
        let result = await service.handle(ServiceRequest(command: "createItem", requestID: UUID().uuidString,
            expectedAccountID: "local", url: added, notes: "fixture"))
        #expect(result.error == nil)
        try await fetcher.waitForRequests(1)
        #expect(await fetcher.requestedURLs() == [added])
        await fetcher.complete(url: added, result: .success(fixture.article(url: added)))
        _ = try await waitForStatus(service, request: fixture.request(url: added), status: .ready)
    }

    @Test("Remove all keeps library and suppresses automatic redownload", .timeLimit(.minutes(1)))
    func removeAllKeepsHistory() async throws {
        let fixture = try ContentFixture(); defer { fixture.remove() }
        try fixture.cache().save(fixture.ready())
        let service = fixture.service(ControlledContentFetcher())
        let removed = await service.handle(ServiceRequest(command: "removeAllDownloads", expectedAccountID: "local"))
        #expect(removed.downloads?.saved == 0)
        #expect(try fixture.cache().read(url: fixture.url).fetch?.status == .removed)
        #expect(try fixture.store.snapshot() == fixture.initialState)
        let fetcher = ControlledContentFetcher()
        let reopened = fixture.service(fetcher)
        _ = await reopened.handle(ServiceRequest(command: "snapshot"))
        #expect(await fetcher.requestedURLs().isEmpty)
        let explicit = await reopened.handle(fixture.request(download: true))
        #expect(explicit.content?.fetch?.status == .loading)
        try await fetcher.waitForRequests(1)
        await fetcher.complete(url: fixture.url, result: .success(fixture.article()))
    }

    @Test("Legacy X embed references are not mistaken for saved posts")
    func legacyXReferenceMigration() throws {
        let fixture = try ContentFixture(); defer { fixture.remove() }
        let url = "https://x.com/example/status/123"
        do {
            let cache = try fixture.cache()
            try cache.save(ContentReply(accountID: "local", url: url,
                snapshot: ContentSnapshot(url: url, kind: .tweet, body: url,
                    extractorVersion: "x-official-embed-reference-1"),
                fetch: ContentFetch(url: url, status: .ready)))
        }
        let migrated = try fixture.cache().read(url: url)
        #expect(migrated.snapshot == nil)
        #expect(migrated.fetch?.status == .unavailable)
    }

}

private struct ContentFixture {
    let root: URL
    let store: LibraryStore
    let initialState: StoreSnapshot
    let url = "https://example.test/article?edition=1#section"
    let secondURL = "https://example.test/article?edition=2#section"
    var cacheURL: URL { store.url.appendingPathExtension("content.sqlite3") }
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("content-tests-\(UUID().uuidString)")
        store = try LibraryStore(url: root.appendingPathComponent("library.sqlite3"), accountID: "local")
        try store.merge([
            ReadingEvent(id: "first", url: url, kind: .occurrence, occurrenceID: "first", occurredAt: Date(timeIntervalSince1970: 10)),
            ReadingEvent(id: "second", url: secondURL, kind: .occurrence, occurrenceID: "second", occurredAt: Date(timeIntervalSince1970: 11))
        ], enqueue: true)
        _ = try store.decide(url: url, occurrenceID: "first", state: .read, requestID: "saved-decision")
        try store.transaction {
            $0.local["selectedConversation"] = "synthetic-self"
            $0.local["collector.synthetic.receipt.opaque"] = "v1:synthetic:decoded"
            $0.local["collector.synthetic.checkpoint"] = "1000"
            $0.cloudToken = Data("synthetic-cloud-token".utf8)
        }
        initialState = try store.snapshot()
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
    func cache() throws -> ContentCache { try ContentCache(url: cacheURL, accountID: "local") }
    func article(url: String? = nil) -> ContentSnapshot {
        ContentSnapshot(url: url ?? self.url, title: "Synthetic article", body: "<p>Unique synthetic article body.</p>", extractorVersion: "test-1")
    }
    func ready() -> ContentReply {
        ContentReply(accountID: "local", url: url, snapshot: article(), fetch: ContentFetch(url: url, status: .ready, attempts: 1))
    }
    func service(_ fetcher: ControlledContentFetcher, unmetered: Bool = true) -> ReadingService {
        ReadingService(options: LaunchOptions(arguments: ["--root", root.path]),
            sourceDatabaseURL: root.appendingPathComponent("unused-synthetic-messages.sqlite"), enrichMetadata: false,
            contentFetcher: fetcher, networkIsUnmetered: { unmetered })
    }
    func request(url: String? = nil, refresh: Bool = false, download: Bool = false) -> ServiceRequest {
        ServiceRequest(command: refresh ? "refreshContent" : (download ? "downloadContent" : "content"),
            expectedAccountID: "local", url: url ?? self.url)
    }
}

private struct SyntheticDownloadFailure: LocalizedError {
    var errorDescription: String? { "secret transport detail that must never be shown" }
}

private actor ControlledContentFetcher: ContentFetching {
    private var urls: [String] = []
    private var waiting: [String: CheckedContinuation<ContentSnapshot, Error>] = [:]
    func fetch(url: String) async throws -> ContentSnapshot {
        urls.append(url)
        return try await withCheckedThrowingContinuation { waiting[url] = $0 }
    }
    func requestedURLs() -> [String] { urls }
    func complete(url: String, result: Result<ContentSnapshot, Error>) {
        waiting.removeValue(forKey: url)?.resume(with: result)
    }
    func waitForRequests(_ count: Int) async throws {
        for _ in 0..<200 {
            if urls.count >= count { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(urls.count >= count, "The service never started the expected content request")
    }
}

private func waitForContent(_ service: ReadingService, request: ServiceRequest) async throws -> ContentReply {
    for _ in 0..<200 {
        let reply = await service.handle(request)
        let content = try #require(reply.content)
        if content.fetch?.status != .loading { return content }
        try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("Content did not reach a terminal state")
    throw SyntheticDownloadFailure()
}

private func waitForStatus(_ service: ReadingService, request: ServiceRequest, status: ContentStatus) async throws -> ContentReply {
    for _ in 0..<200 {
        let reply = await service.handle(request)
        let content = try #require(reply.content)
        if content.fetch?.status == status { return content }
        try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("Content did not reach expected status \(status)")
    throw SyntheticDownloadFailure()
}
