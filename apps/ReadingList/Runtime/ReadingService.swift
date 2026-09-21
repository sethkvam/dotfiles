import Foundation
import LinkPresentation
import Network

private final class DownloadNetwork: @unchecked Sendable {
    static let shared = DownloadNetwork()
    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var available = false
    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            self?.lock.lock(); self?.available = path.status == .satisfied && !path.isExpensive && !path.isConstrained; self?.lock.unlock()
        }
        monitor.start(queue: DispatchQueue(label: "Later.download-network"))
    }
    var unmetered: Bool { lock.lock(); defer { lock.unlock() }; return available }
}

/// Phone owns this actor directly. On Mac only ReadingCollector constructs it.
actor ReadingService {
    private let options: LaunchOptions
    private var store: LibraryStore?
    private var transport: (any CloudTransport)?
    private var selector: AccountStoreSelector?
    private var sync: SyncCoordinator?
    private var canMutate = true
    private var accountStatus: String?
    private var enrichmentRunning = false
    private var lastSyncAttempt = Date.distantPast
    private let sourceDatabaseURL: URL?
    private let enrichMetadata: Bool
    private let contentFetcher: any ContentFetching
    private var contentCache: ContentCache?
    private var contentOwner: String?
    private var contentGeneration = UUID()
    private var contentJobs: [String: Task<Void, Never>] = [:]
    private var downloadLoop: Task<Void, Never>?
    private var summaryLedger: SummaryLedger?
    private let summaryProvider: any SummaryProviding
    private let summaryCredential: (any SummaryCredentialStoring)?
    private var summaryJob: Task<Void, Never>?
    private var summaryStatus: String?
    private var storagePaused = false
    private let networkIsUnmetered: @Sendable () -> Bool
    init(options: LaunchOptions, sourceDatabaseURL: URL? = nil, enrichMetadata: Bool = true,
         contentFetcher: any ContentFetching = DefaultContentFetcher(),
         syncTransport: (any CloudTransport)? = nil,
         summaryProvider: any SummaryProviding = OpenAISummaryProvider(),
         summaryCredential: (any SummaryCredentialStoring)? = nil,
         networkIsUnmetered: @escaping @Sendable () -> Bool = { DownloadNetwork.shared.unmetered }) {
        self.options = options
        self.transport = syncTransport
        self.summaryProvider = summaryProvider
#if os(macOS)
        self.summaryCredential = summaryCredential ?? SummaryCredential(namespace: OpaqueIdentity.hash(options.summaryRoot.path))
#else
        self.summaryCredential = nil
#endif
        self.sourceDatabaseURL = sourceDatabaseURL
        self.enrichMetadata = enrichMetadata
        self.contentFetcher = contentFetcher
        self.networkIsUnmetered = networkIsUnmetered
    }

    private func prepare() async throws {
#if os(macOS)
        if summaryLedger == nil {
            do { summaryLedger = try SummaryLedger(url: options.summaryRoot.appendingPathComponent("usage.sqlite3")) }
            catch { summaryStatus = SummaryError.ledger.localizedDescription }
        }
#endif
        if options.cloudContainer != nil || transport != nil {
            if transport == nil, let container = options.cloudContainer { transport = CloudKitTransport(containerIdentifier: container) }
            if selector == nil { selector = AccountStoreSelector(directory: options.root.appendingPathComponent("accounts")) }
            let selection = try await selector!.select(using: transport!)
            let oldID = store?.accountID
            store = selection.store; canMutate = selection.canMutate; accountStatus = selection.status
            if options.cloudFixture, selection.canSync, let store { try DemoLibrary.seedCloudVerification(store) }
            if oldID != store?.accountID || sync == nil {
                sync = store.map { SyncCoordinator(store: $0, transport: transport!) }
            }
        } else if store == nil {
            store = try LibraryStore(url: options.root.appendingPathComponent("library.sqlite3"), accountID: options.demo ? "demo" : "local")
            if options.demo && !options.empty { try options.publicReaderDemo ? DemoLibrary.seedPublicExamples(store!) : DemoLibrary.seed(store!) }
            if options.failure { try store?.transaction { $0.local["collection.status"] = "Collection failed · demo permission error" } }
        }
        if let contentOwner, contentOwner != store?.accountID || !canMutate {
            contentJobs.values.forEach { $0.cancel() }; contentJobs.removeAll()
            contentGeneration = UUID(); contentCache = nil; self.contentOwner = nil; storagePaused = false
        }
        if canMutate, let store {
            try ensureContentCache(store)
            if !storagePaused {
                do { try discoverContent(store) }
                catch { if let contentCache { pauseForStorage(contentCache) } }
            }
            startDownloadLoop()
        }
    }
    func handle(_ request: ServiceRequest) async -> ServiceReply {
        do {
            try await prepare()
#if os(macOS)
            // Configuration and accounting belong to this Mac, even while iCloud is signed out.
            if ["summarySettings", "summaryKey", "removeSummaryKey"].contains(request.command) {
                switch request.command {
                case "summarySettings":
                    guard let settings = request.summarySettings, let summaryLedger else { throw SummaryError.ledger }
                    try summaryLedger.configure(settings)
                case "summaryKey":
                    guard let key = request.apiKey, let summaryCredential else { throw SummaryError.credential }
                    try summaryCredential.save(key)
                default: try summaryCredential?.remove()
                }
                summaryStatus = nil
                pumpSummaries()
                return try store.map { try makeReply($0) } ?? ServiceReply(summaryUsage: summariesUsage(), canMutate: false)
            }
#endif
            guard let store else { return ServiceReply(summaryUsage: summariesUsage(), syncStatus: accountStatus ?? "Sign in to iCloud", canMutate: false) }
            if request.command != "snapshot" {
                guard canMutate, request.expectedAccountID == store.accountID else { throw LibraryError.wrongAccount }
            }
            if request.command == "notes" {
                guard let id = request.url else { throw LibraryError.missingOccurrence }
                return ServiceReply(notes: try store.notes(for: id), canMutate: canMutate, accountID: store.accountID)
            }
            if ["content", "downloadContent", "refreshContent", "removeContent"].contains(request.command) {
                guard let url = request.url, try store.snapshot().events.contains(where: { $0.kind == .occurrence && $0.url == url }) else { throw LibraryError.missingOccurrence }
                if request.command == "downloadContent" || request.command == "refreshContent" {
                    try enqueueContent(url: url, store: store, refresh: request.command == "refreshContent", explicit: true)
                } else if request.command == "removeContent" { try removeContent(url: url) }
                pumpContent()
                return ServiceReply(content: try contentCache!.read(url: url), downloads: downloadSummary(), canMutate: canMutate, accountID: store.accountID)
            }
            if ["downloadAll", "cancelDownloads", "retryFailed", "removeAllDownloads"].contains(request.command) {
                switch request.command {
                case "downloadAll": try downloadAll(store: store, allowsCellular: request.allowsCellular ?? false)
                case "cancelDownloads": try cancelDownloads()
                case "retryFailed": try retryFailed()
                default: try removeAllDownloads()
                }
                pumpContent()
                return ServiceReply(downloads: downloadSummary(), canMutate: canMutate, accountID: store.accountID)
            }
            var createdItemID: String?
            var eventID: String?
            var conversations: [ConversationChoice] = []
            switch request.command {
            case "retrySummaries":
#if os(macOS)
                guard summaryJob == nil, let summaryLedger else { throw SummaryError.ledger }
                // Explicit retries keep the old attempt costs/reservations.
                // Clearing local receipts never changes owner title events.
                try store.transaction { state in
                    state.local = state.local.filter { !$0.key.hasPrefix("summary-attempt:") }
                }
                try summaryLedger.clearFailure()
                summaryStatus = nil
#endif
            case "editTitle":
                guard let url = request.url, let text = request.text else { throw LibraryError.invalidEvent }
                _ = try store.setSummary(url: url, value: SummaryTitle(kind: .edited, text: text), requestID: request.requestID)
            case "regenerateTitle":
                guard let url = request.url else { throw LibraryError.invalidEvent }
                let current = SummaryTitleProjection.read(url: url, events: try store.snapshot().events)
                // The owner's request synchronizes to the Mac and retains the usable heading.
                if let previous = try store.snapshot().events.first(where: { $0.id == request.requestID }) {
                    guard previous.kind == .summaryTitle, previous.summary?.kind == .regenerate, previous.url == url else { throw LibraryError.conflictingEvent }
                } else {
                    _ = try store.setSummary(url: url, value: SummaryTitle(kind: .regenerate, text: current.text), requestID: request.requestID)
                }

            case "createItem":
                createdItemID = try store.createItem(url: request.url, text: request.text, notes: request.notes ?? "", requestID: request.requestID)
            case "saveNotes":
                guard let id = request.url, let notes = request.notes, let expected = request.expectedNotes else { throw LibraryError.invalidEvent }
                try store.saveNotes(notes, for: id, replacing: expected)
            case "setCategory":
                guard let id = request.categoryID, let name = request.categoryName else { throw LibraryError.invalidEvent }
                _ = try store.setCategory(id: id, name: name, color: request.categoryColor, parentID: request.categoryParentID, requestID: request.requestID)
            case "deleteCategory":
                guard let id = request.categoryID else { throw LibraryError.invalidEvent }
                _ = try store.deleteCategory(id: id, requestID: request.requestID)
            case "assignCategory":
                guard let id = request.categoryID, let url = request.url, let assigned = request.assigned else { throw LibraryError.invalidEvent }
                _ = try store.assignCategory(url: url, categoryID: id, assigned: assigned, requestID: request.requestID)
            case "decide":
                guard let url = request.url, let occurrence = request.occurrenceID, let state = request.state else { throw LibraryError.invalidEvent }
                if url.hasPrefix("local-text:") {
                    guard url == occurrence else { throw LibraryError.missingOccurrence }
                    eventID = try store.decideText(id: url, state: state, requestID: request.requestID)
                } else {
                    eventID = try store.decide(url: url, occurrenceID: occurrence, state: state, requestID: request.requestID).id
                }
            case "undo":
                guard let id = request.eventID else { throw LibraryError.missingDecision }
                if try store.snapshot().localTexts?.decisions.contains(where: { $0.id == id }) == true {
                    eventID = try store.undoText(eventID: id, requestID: request.requestID)
                } else { eventID = try store.undo(eventID: id, requestID: request.requestID).id }
            case "seed": if options.demo { try DemoLibrary.seed(store) }
            case "failure": if options.demo { try store.transaction { $0.local["collection.status"] = "Collection failed · demo permission error" } }
#if os(macOS)
            case "conversations":
                if options.demo {
                    // Exercise the real picker with enough synthetic rows to require scrolling.
                    conversations = (1...300).map {
                        ConversationChoice(id: "synthetic-\($0)", title: String(format: "Synthetic conversation %03d", $0))
                    } + [ConversationChoice(id: "synthetic-self", title: "Synthetic self-conversation")]
                }
                else { conversations = try SQLiteMessagesSource.conversations(databaseURL: messagesURL).map { ConversationChoice(id: $0.id, title: $0.title) } }
            case "selectConversation":
                guard let id = request.conversationID else { throw LibraryError.invalidEvent }
                // Validate current metadata choices locally before persisting any selection.
                if !options.demo {
                    guard try SQLiteMessagesSource.conversations(databaseURL: messagesURL).contains(where: { $0.id == id }) else { throw LibraryError.invalidEvent }
                }
                try store.transaction { $0.local["selectedConversation"] = id }
                try collect(previousMonth: false)
            case "collect": try collect(previousMonth: false)
            case "import": try collect(previousMonth: true)
#endif
            case "snapshot":
                if Date().timeIntervalSince(lastSyncAttempt) >= 60 { Task { await self.synchronize() } }
            default: break
            }
            if !storagePaused {
                do { try discoverContent(store) }
                catch { if let contentCache { pauseForStorage(contentCache) } }
            }
            pumpContent()
            pumpSummaries()
            if ["editTitle", "regenerateTitle", "createItem", "decide", "undo", "setCategory", "deleteCategory", "assignCategory"].contains(request.command) { Task { await self.synchronize() } }
            var reply = try makeReply(store)
            reply.createdItemID = createdItemID
            reply.eventID = eventID; reply.conversations = conversations
            return reply
        } catch {
            var reply = store.flatMap { try? makeReply($0) } ?? ServiceReply()
            // Source adapters may include OS path diagnostics; expose bounded safe descriptions.
            reply.error = Self.safeDescription(error)
            return reply
        }
    }
#if os(macOS)
    private var messagesURL: URL { sourceDatabaseURL ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Messages/chat.db") }
    private func collect(previousMonth: Bool) throws {
        guard let store, canMutate else { throw LibraryError.wrongAccount }
        if options.demo {
            if !options.failure { try store.transaction { $0.local["collection.status"] = "Synthetic library · collection is off" } }
            return
        }
        do {
            guard let id = try store.snapshot().local["selectedConversation"] else {
                throw MessagesSourceError.invalidConversation
            }
            let source = SQLiteMessagesSource(databaseURL: messagesURL, conversationID: id)
            let pipeline = CollectorPipeline(source: source, store: store)
            _ = try previousMonth ? pipeline.importPreviousMonth() : pipeline.collect()
            Task { await self.enrichTitles() }
        } catch {
            let detail = Self.safeDescription(error)
            try? store.transaction { $0.local["collection.status"] = "Collection failed · " + detail }
            throw error
        }
    }
#endif
    private static func safeDescription(_ error: Error) -> String {
#if os(macOS)
        if let error = error as? MessagesSourceError { return error.localizedDescription }
#endif
        if let error = error as? SummaryError { return error.localizedDescription }
        if let error = error as? LibraryError { return error.localizedDescription }
        return "The operation failed. Saved links are safe. Check collection permissions or retry."
    }
    private func makeReply(_ store: LibraryStore) throws -> ServiceReply {
        let snapshot = try store.snapshot()
        let cloudStatus = try? SyncStatus.read(from: store)
#if os(macOS)
        let collectionText = snapshot.local["collection.status"] ?? "Collection has not been set up"
#else
        let collectionText = options.demo ? (snapshot.local["collection.status"] ?? "Synthetic library · collection is off") : "Collection runs on your Mac · new links wait while it sleeps"
#endif
        let syncText: String
        if options.demo { syncText = "Demo · saved locally, no iCloud" }
        else if options.cloudContainer == nil { syncText = "Saved locally · iCloud setup required" }
        else if !canMutate { syncText = accountStatus ?? "Account paused" }
        else { syncText = "\(cloudStatus?.detail ?? accountStatus ?? "iCloud waiting") · \(snapshot.pendingEventIDs.count) pending" }
        return ServiceReply(summaryUsage: summariesUsage(), categories: CategoryProjection.categories(events: snapshot.events),
                            assignments: CategoryProjection.assignments(events: snapshot.events),
                            downloads: downloadSummary(),
                            items: (LibraryProjection.items(events: snapshot.events) + (snapshot.localTexts?.items ?? [])).sorted(by: LibraryProjection.newestFirst),
                            collectionStatus: collectionText,
                            syncStatus: syncText, selectedConversationID: snapshot.local["selectedConversation"],
                            canMutate: canMutate, accountID: snapshot.accountID)
    }
    private func ensureContentCache(_ store: LibraryStore) throws {
        guard contentOwner != store.accountID || contentCache == nil else { return }
        contentJobs.values.forEach { $0.cancel() }; contentJobs.removeAll()
        contentGeneration = UUID()
        let cache = try ContentCache(url: store.url.appendingPathExtension("content.sqlite3"), accountID: store.accountID)
        contentCache = cache; contentOwner = store.accountID
        storagePaused = (try cache.metadata("storage-paused")) == "1"
    }
    private func discoverContent(_ store: LibraryStore) throws {
        guard let cache = contentCache else { return }
        let urls = try store.snapshot().events.filter { $0.kind == .occurrence }.map(\.url)
        _ = try cache.discover(urls)
    }
    private func downloadSummary() -> DownloadSummary {
        var summary = (try? contentCache?.summary()) ?? DownloadSummary()
        summary.unmetered = options.demo || networkIsUnmetered()
        summary.storagePaused = storagePaused
        return summary
    }
    private func startDownloadLoop() {
        guard downloadLoop == nil else { return }
        downloadLoop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pumpContent()
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                await self?.summaryTick()
            }
        }
    }
    private func enqueueContent(url: String, store: LibraryStore, refresh: Bool, explicit: Bool,
                                batchID: String? = nil, allowsCellular: Bool = false) throws {
        guard let cache = contentCache, cache.accountID == store.accountID else { throw LibraryError.wrongAccount }
        var value = try cache.read(url: url)
        if value.snapshot != nil && !refresh { return }
        if value.fetch?.status == .loading { return }
        if value.fetch?.status == .removed && !explicit && batchID == nil { return }
        value.fetch = ContentFetch(url: url, status: .queued, attempts: 0,
            batchID: batchID, allowsCellular: allowsCellular, explicit: explicit)
        try cache.save(value)
        if explicit && storagePaused {
            storagePaused = false
            try? cache.setMetadata("storage-paused", value: "0")
        }
    }
    private func downloadAll(store: LibraryStore, allowsCellular: Bool) throws {
        guard let cache = contentCache else { return }
        let batch = UUID().uuidString
        try cache.setMetadata("current-batch", value: batch)
        try cache.setMetadata("batch-cancelled", value: "")
        let urls = Set(try store.snapshot().events.filter { $0.kind == .occurrence }.map(\.url))
        for url in urls {
            let existing = try cache.read(url: url)
            guard existing.snapshot == nil else { continue }
            if existing.fetch?.status == .loading {
                var value = existing
                value.fetch?.batchID = batch
                value.fetch?.allowsCellular = allowsCellular
                try cache.save(value)
            } else {
                try enqueueContent(url: url, store: store, refresh: false, explicit: false,
                                   batchID: batch, allowsCellular: allowsCellular)
            }
        }
        storagePaused = false
        try cache.setMetadata("storage-paused", value: "0")
    }
    private func cancelDownloads() throws {
        guard let cache = contentCache, let batch = try cache.metadata("current-batch") else { return }
        try cache.setMetadata("batch-cancelled", value: batch)
        for var value in try cache.records() where value.fetch?.batchID == batch &&
            (value.fetch?.status == .queued || value.fetch?.status == .loading) {
            contentJobs[value.url]?.cancel()
            value.fetch?.status = .cancelled
            value.fetch?.retryAt = nil
            value.fetch?.message = "This batch was cancelled. Download now to resume this link."
            try cache.save(value)
        }
    }
    private func retryFailed() throws {
        guard let cache = contentCache else { return }
        for var value in try cache.records() where value.fetch?.status == .failure || value.fetch?.status == .unavailable || value.fetch?.status == .stale {
            value.fetch?.status = .queued
            value.fetch?.attempts = 0
            value.fetch?.retryAt = nil
            value.fetch?.message = nil
            // Retry failed acts on the whole library, so it follows the same
            // unmetered network rule as other bulk work.
            value.fetch?.explicit = false
            value.fetch?.allowsCellular = false
            try cache.save(value)
        }
        storagePaused = false
        try cache.setMetadata("storage-paused", value: "0")
    }
    private func removeContent(url: String) throws {
        guard let cache = contentCache else { return }
        contentJobs[url]?.cancel()
        var value = try cache.read(url: url)
        value.snapshot = nil
        value.fetch = ContentFetch(url: url, status: .removed, message: "Download removed from this device.")
        try cache.save(value)
    }
    private func removeAllDownloads() throws {
        guard let cache = contentCache else { return }
        for value in try cache.records() {
            try removeContent(url: value.url)
        }
        cache.compactAfterRemoval()
        storagePaused = false
        try cache.setMetadata("storage-paused", value: "0")
    }
    private func pumpContent() {
        guard !storagePaused, let cache = contentCache, canMutate else { return }
        let now = Date()
        guard let values = try? cache.records() else { return }
        let pending = values.filter {
            $0.fetch?.status == .queued && ($0.fetch?.retryAt ?? .distantPast) <= now &&
            (options.demo || networkIsUnmetered() || $0.fetch?.explicit == true || $0.fetch?.allowsCellular == true)
        }.sorted {
            let left = $0.fetch?.explicit == true ? 0 : ($0.fetch?.batchID == nil ? 2 : 1)
            let right = $1.fetch?.explicit == true ? 0 : ($1.fetch?.batchID == nil ? 2 : 1)
            return left == right ? $0.url < $1.url : left < right
        }
        for var value in pending where contentJobs.count < 2 {
            let url = value.url
            guard contentJobs[url] == nil else { continue }
            let attempt = (value.fetch?.attempts ?? 0) + 1
            value.fetch?.status = .loading
            value.fetch?.attempts = attempt
            value.fetch?.retryAt = nil
            do { try cache.save(value) }
            catch { pauseForStorage(cache); return }
            let generation = contentGeneration
            let fetcher = contentFetcher
            let demo = options.demo && !options.publicReaderDemo
            let scenario = options.readerScenario
            let allowExpensive = value.fetch?.explicit == true || value.fetch?.allowsCellular == true
            contentJobs[url] = Task { [weak self] in
                let result: Result<ContentSnapshot, Error>
                do {
                    let snapshot = try await (demo ? Self.demoContent(url: url, scenario: scenario, attempt: attempt) :
                        fetcher.fetch(url: url, allowExpensive: allowExpensive))
                    result = .success(snapshot)
                } catch { result = .failure(error) }
                await self?.finishContent(url: url, generation: generation, cache: cache, result: result)
            }
        }
    }
    private func pauseForStorage(_ cache: ContentCache) {
        storagePaused = true
        try? cache.setMetadata("storage-paused", value: "1")
    }
    private func finishContent(url: String, generation: UUID, cache: ContentCache, result: Result<ContentSnapshot, Error>) async {
        defer { if generation == contentGeneration { contentJobs[url] = nil; pumpContent() } }
        do { try await prepare() } catch { return }
        guard generation == contentGeneration, store?.accountID == cache.accountID, canMutate,
              var value = try? cache.read(url: url), value.fetch?.status == .loading else { return }
        switch result {
        case .success(let snapshot):
            guard snapshot.url == url, !snapshot.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  snapshot.body.utf8.count <= ContentCache.bodyLimit else {
                failContent(url: url, cache: cache, message: "The source did not provide readable content.", unavailable: true)
                return
            }
            value.snapshot = snapshot
            value.fetch?.status = .ready
            value.fetch?.message = (snapshot.missingMedia ?? 0) > 0 ? "Some media unavailable." : nil
            do { try cache.save(value); pumpSummaries() } catch { pauseForStorage(cache) }
        case .failure(let error):
            if error is CancellationError { return }
            failContent(url: url, cache: cache,
                message: (error as? ContentError)?.localizedDescription ?? "The download failed. Retry or open the original website.",
                unavailable: (error as? ContentError)?.isUnavailable == true)
        }
    }
    private func failContent(url: String, cache: ContentCache, message: String, unavailable: Bool = false) {
        guard var value = try? cache.read(url: url), value.fetch?.status == .loading else { return }
        let attempts = value.fetch?.attempts ?? 1
        if !unavailable && attempts < 3 {
            value.fetch?.status = .queued
            value.fetch?.retryAt = Date().addingTimeInterval(pow(3, Double(attempts)) * 5)
        } else {
            value.fetch?.status = value.snapshot != nil ? .stale : (unavailable ? .unavailable : .failure)
            value.fetch?.retryAt = nil
        }
        value.fetch?.message = message
        do { try cache.save(value) } catch { pauseForStorage(cache) }
    }
    private static func demoContent(url: String, scenario: String, attempt: Int) async throws -> ContentSnapshot {
        try await Task.sleep(for: .milliseconds(400))
        if scenario == "unavailable" { throw ContentError.unavailable }
        if scenario == "refreshFailure" && attempt > 1 { throw ContentError.network }
        return ContentSnapshot(url: url, title: "A quieter place to read", byline: "Later demo", body:
            "<h2>A quieter place to read</h2><p>This synthetic article is saved on this device. Opening it leaves your reading decision unchanged.</p><h3>Make room for the useful things</h3>" +
            String(repeating: "<p>Good tools give a small idea room to grow. Read at your own pace, follow a link when you want more context, and return to your library whenever you are ready.</p>", count: 12) +
            "<p><a href=\"https://example.com/context\">More context</a></p>", extractorVersion: "synthetic-1")
    }
    func tick() async {
        do { try await prepare() } catch { return }
#if os(macOS)
        if options.demo || (try? store?.snapshot().local["selectedConversation"]) != nil {
            try? collect(previousMonth: false)
        }
#endif
        await synchronize()
    }
    private func synchronize() async {
        lastSyncAttempt = Date()
        if let sync { _ = await sync.run() }
        if let store, canMutate { try? discoverContent(store); pumpContent(); pumpSummaries() }
    }
    private func enrichTitles() async {
        guard enrichMetadata, !enrichmentRunning, !options.demo, let capturedStore = store, canMutate else { return }
        enrichmentRunning = true; defer { enrichmentRunning = false }
        let snapshot = try? capturedStore.snapshot()
        let items = LibraryProjection.items(events: snapshot?.events ?? []).filter {
            $0.title == nil && Date().timeIntervalSince1970 - (Double(snapshot?.local["titleRetry:\(OpaqueIdentity.hash($0.url))"] ?? "0") ?? 0) > 86_400
        }.prefix(5)
        for item in items {
            guard let url = URL(string: item.url) else { continue }
            let provider = LPMetadataProvider(); provider.timeout = 10; provider.shouldFetchSubresources = false
            do {
                let metadata = try await provider.startFetchingMetadata(for: url)
                guard let title = metadata.title, !title.isEmpty else { continue }
                // Metadata belongs to the captured account and never mutates reading decisions.
                try capturedStore.transaction { state in
                    guard state.clock < Int64.max else { throw LibraryError.clockExhausted }
                    try state.insert(ReadingEvent(id: UUID().uuidString, url: item.url, kind: .metadata,
                        occurrenceID: item.occurrenceID, occurredAt: Date(), clock: state.clock + 1,
                        deviceID: state.deviceID, title: String(title.prefix(4096))), enqueue: true)
                }
            } catch { }
            try? capturedStore.transaction { $0.local["titleRetry:\(OpaqueIdentity.hash(item.url))"] = String(Date().timeIntervalSince1970) }
        }
    }
    private func summariesUsage() -> SummaryUsage? {
#if os(macOS)
        guard var usage = try? summaryLedger?.usage() else { return nil }
        usage.credentialConfigured = (try? summaryCredential?.read()) != nil
        if let summaryStatus { usage.status = summaryStatus }
        else if !usage.settings.enabled { usage.status = "Summaries paused" }
        else if let failure = try? summaryLedger?.state().failure { usage.status = failure.message }
        else if !usage.credentialConfigured { usage.status = "Set up an API key to generate summaries" }
        else if usage.remaining == 0 { usage.status = "Summaries paused · monthly budget is reserved or spent" }
        else { usage.status = summaryJob == nil ? "Ready · saved content is checked automatically" : "Generating a summary…" }
        return usage
#else
        return nil
#endif
    }
    private func summaryTick() async {
        do { try await prepare(); pumpSummaries() } catch { }
    }
    private func pumpSummaries() {
#if os(macOS)
        guard summaryJob == nil, canMutate, let store, let cache = contentCache, let ledger = summaryLedger else { return }
        do {
            let ledgerState = try ledger.state()
            let settings = ledgerState.settings
            guard ledgerState.failure == nil, settings.enabled, let key = try summaryCredential?.read(),
                  let rate = SummaryRate.supported.first(where: { $0.model == settings.model }) else { return }
            let state = try store.snapshot()
            let records = try cache.records()
            for item in LibraryProjection.items(events: state.events) {
                let title = SummaryTitleProjection.read(url: item.url, events: state.events)
                if let resultID = title.resultID, state.events.contains(where: { $0.id == resultID && $0.summary?.kind == .generated }) {
                    // Recover a crash after the title commit but before success accounting.
                    try ledger.markSuccessful(id: resultID)
                }
                guard title.acceptsGeneration else { continue }
                guard let record = records.first(where: { $0.url == item.url }) else { continue }
                guard let snapshot = record.snapshot else {
                    if record.fetch?.status == .unavailable && title.needsGeneration {
                        _ = try store.setSummary(url: item.url, value: SummaryTitle(kind: .unavailable, ownerID: title.ownerID))
                    }
                    continue
                }
                // One automatic attempt per saved public revision and owner request.
                // Newly readable content can recover an unavailable fallback; stable titles never churn.
                let revision = OpaqueIdentity.hash(snapshot.body + "\u{0}" + (snapshot.title ?? "") + "\u{0}" + (snapshot.byline ?? ""))
                let receipt = "summary-attempt:" + OpaqueIdentity.hash(item.url + "\u{0}" + (title.ownerID ?? "initial") + "\u{0}" + revision)
                if let interrupted = state.local[receipt] {
                    if interrupted != "insufficient-source" {
                        try ledger.finish(id: interrupted, outcome: .uncertain, tokens: nil, responseID: nil, priced: false)
                    }
                    if title.unavailable { continue }
                    // A crash after reservation never silently resubmits. Keep accounting unresolved.
                    _ = try store.setSummary(url: item.url, value: SummaryTitle(kind: .unavailable, ownerID: title.ownerID))
                    continue
                }
                let source: PublicSummarySource
                do { source = try PublicSummarySource(snapshot: snapshot) }
                catch {
                    try store.transaction { $0.local[receipt] = "insufficient-source" }
                    _ = try store.setSummary(url: item.url, value: SummaryTitle(kind: .unavailable, ownerID: title.ownerID))
                    continue
                }
                let body = try OpenAISummaryProvider.body(source: source, model: rate.model)
                let id = UUID().uuidString
                _ = try ledger.reserve(id: id, rate: rate, inputBound: body.count + 4096, outputBound: OpenAISummaryProvider.outputLimit)
                try store.transaction { $0.local[receipt] = id }
                let generation = contentGeneration
                summaryStatus = nil
                summaryJob = Task { [weak self] in
                    await self?.generateSummary(snapshot: snapshot, source: source, title: title, store: store,
                        cache: cache, generation: generation, receipt: receipt, id: id, body: body, key: key, rate: rate, ledger: ledger)
                    await self?.summaryFinished()
                }
                return
            }
        } catch { summaryStatus = Self.safeDescription(error) }
#endif
    }
    private func summaryFinished() { summaryJob = nil; pumpSummaries() }
    private func summaryIsCurrent(snapshot: ContentSnapshot, title: SummaryTitleProjection, store captured: LibraryStore,
                                  cache: ContentCache, generation: UUID) throws -> Bool {
        guard canMutate, store?.accountID == captured.accountID, contentGeneration == generation,
              cache.accountID == captured.accountID, try cache.read(url: snapshot.url).snapshot == snapshot else { return false }
        let current = SummaryTitleProjection.read(url: snapshot.url, events: try captured.snapshot().events)
        return current.ownerID == title.ownerID && current.resultID == title.resultID && current.acceptsGeneration
    }
    private func generateSummary(snapshot: ContentSnapshot, source: PublicSummarySource, title: SummaryTitleProjection,
                                 store captured: LibraryStore, cache: ContentCache, generation: UUID, receipt: String,
                                 id initialID: String, body initialBody: Data, key: String, rate: SummaryRate, ledger: SummaryLedger) async {
        var id = initialID, body = initialBody
        for attempt in 0..<2 {
            let result: SummaryProviderReply
            do { result = try await summaryProvider.generate(body: body, key: key, requestID: id, model: rate.model) }
            catch { result = SummaryProviderReply(failure: SummaryFailure(kind: .connection)) }
            do {
                // Refresh the account before accepting any callback, including a format repair.
                try await prepare()
                let current = try summaryIsCurrent(snapshot: snapshot, title: title, store: captured, cache: cache, generation: generation)
                try ledger.finish(id: id, outcome: result.valid && result.title != nil ? .discarded : .failed,
                                  tokens: result.tokens, responseID: result.responseID, priced: result.priced, failure: result.failure)
                // Provider failures stop the Mac queue, including across restart.
                // Never turn an account-wide error into unavailable sources.
                if let failure = result.failure { summaryStatus = failure.message; return }
                guard current else {
                    // Allow a new saved revision to be considered, without reusing this attempt.
                    try captured.transaction { $0.local.removeValue(forKey: receipt) }
                    return
                }
                if result.valid {
                    _ = try captured.setSummary(url: snapshot.url,
                        value: SummaryTitle(kind: result.title == nil ? .unavailable : .generated, text: result.title, ownerID: title.ownerID), requestID: id)
                    if result.title != nil { try ledger.markSuccessful(id: id) }
                    await synchronize()
                    return
                }
                if attempt == 0 && result.repairable {
                    body = try OpenAISummaryProvider.body(source: source, model: rate.model, repair: true)
                    id = UUID().uuidString
                    do {
                        _ = try ledger.reserve(id: id, rate: rate, inputBound: body.count + 4096, outputBound: OpenAISummaryProvider.outputLimit)
                        try captured.transaction { $0.local[receipt] = id }
                        continue
                    } catch { summaryStatus = Self.safeDescription(error) }
                }
                _ = try captured.setSummary(url: snapshot.url, value: SummaryTitle(kind: .unavailable, ownerID: title.ownerID))
                await synchronize()
                return
            } catch {
                // Failure to settle must retain the durable reservation and remain visible.
                summaryStatus = Self.safeDescription(error)
                return
            }
        }
    }

}
