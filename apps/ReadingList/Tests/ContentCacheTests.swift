import Foundation
import Testing
@testable import ReadingCore

@Suite("Local content cache — synthetic fixtures only")
struct ContentCacheTests {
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
        #expect(saved.fetch?.status == .stale)
        #expect(saved.fetch?.attempts == 2)
        #expect(saved.fetch?.retryAt == nil)
        #expect(saved.fetch?.message?.contains("interrupted") == true)
        let empty = try recovered.read(url: fixture.secondURL)
        #expect(empty.snapshot == nil)
        #expect(empty.fetch?.status == .failure)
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

    @Test("Age marks an article stale without dropping the body")
    func agedArticle() throws {
        let fixture = try ContentFixture()
        defer { fixture.remove() }
        let cache = try fixture.cache()
        let original = fixture.ready()
        try cache.save(original)
        let aged = try cache.read(url: fixture.url, now: original.snapshot!.fetchedAt.addingTimeInterval(8 * 86400))
        #expect(aged.fetch?.status == .stale)
        #expect(aged.snapshot == original.snapshot)
    }

    @Test("Eviction is bounded and leaves reading decisions unchanged")
    func boundedRows() throws {
        let fixture = try ContentFixture()
        defer { fixture.remove() }
        let cache = try fixture.cache()
        for index in 0...ContentCache.rowLimit {
            let url = "https://example.test/article?index=\(index)"
            try cache.save(ContentReply(accountID: "local", url: url,
                snapshot: ContentSnapshot(url: url, body: "<p>Synthetic \(index)</p>", extractorVersion: "test-1")))
        }
        var retained = 0
        for index in 0...ContentCache.rowLimit {
            if try cache.read(url: "https://example.test/article?index=\(index)").snapshot != nil { retained += 1 }
        }
        #expect(retained == ContentCache.rowLimit)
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
        #expect(first.content?.fetch?.status == .loading)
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
        _ = await service.handle(fixture.request())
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
        #expect(failed.fetch?.status == .stale)
        #expect(failed.fetch?.retryAt != nil)
        #expect(failed.fetch?.message?.contains("secret") == false)
        _ = await service.handle(fixture.request(refresh: true))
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
    func service(_ fetcher: ControlledContentFetcher) -> ReadingService {
        ReadingService(options: LaunchOptions(arguments: ["--root", root.path]),
            sourceDatabaseURL: root.appendingPathComponent("unused-synthetic-messages.sqlite"), enrichMetadata: false, contentFetcher: fetcher)
    }
    func request(url: String? = nil, refresh: Bool = false) -> ServiceRequest {
        ServiceRequest(command: refresh ? "refreshContent" : "content", expectedAccountID: "local", url: url ?? self.url)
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
