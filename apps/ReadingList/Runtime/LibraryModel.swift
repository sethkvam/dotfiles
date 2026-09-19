import Foundation
import Observation
#if os(macOS)
import AppKit
import ServiceManagement
#else
import UIKit
#endif

@MainActor @Observable final class LibraryModel {
    var items: [LibraryItem] = []
    var categories: [Category] = []
    var assignments: [ItemCategory] = []
    var content: ContentReply?
    var contentURL: String?
    private var contentSelection = UUID()
    var collectionStatus = "Connecting to library…"
    var syncStatus = "Checking saved state…"
    var errorMessage: String?
    var undoEventID: String?
    var undoMessage: String?
    var isBusy = false
    var collectionActivity: String?
    var isDemo: Bool { options.demo }
    var conversations: [ConversationChoice] = []
    var selectedConversationID: String?
    var canMutate = true
    private let options = LaunchOptions()
    private var accountSession = AccountSession()
    var accountGeneration: UInt64 { accountSession.generation }
    private var accountID: String? { accountSession.accountID }
    private var refreshTask: Task<Void, Never>?
    private var refreshing = false
#if os(macOS)
    private var launchedHelper = false
#else
    private var service: ReadingService?
#endif
    init() {
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                await self.refresh()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
    private func request(_ originalRequest: ServiceRequest) async throws -> ServiceReply {
        var request = originalRequest
        request.expectedAccountID = accountID
#if os(macOS)
        if !launchedHelper {
            launchedHelper = true
            if (try? await Task.detached { [options] in try LocalSocket.request(ServiceRequest(command: "snapshot"), root: options.root) }.value) == nil {
                let registered = !options.demo && SMAppService.agent(plistName: "com.sethkvam.Later.collector.plist").status == .enabled
                if !registered {
                let process = Process()
                process.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/ReadingCollector")
                var args = ["--root", options.root.path]
                if options.demo { args.append("--demo") }
                if options.publicReaderDemo { args.append("--public-reader-demo") }
                if options.readerScenario == "unavailable" { args.append("--reader-unavailable") }
                if options.readerScenario == "refreshFailure" { args.append("--reader-refresh-failure") }
                if options.empty { args.append("--empty-demo") }
                if options.failure { args.append("--failure-demo") }
                if options.cloudFixture { args.append("--cloud-fixture") }
                process.arguments = args
                process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
                try process.run()
                }
                for _ in 0..<30 {
                    if FileManager.default.fileExists(atPath: options.root.appendingPathComponent("library.sock").path) { break }
                    try await Task.sleep(for: .milliseconds(100))
                }
            }
        }
        do { return try await Task.detached { [options] in try LocalSocket.request(request, root: options.root) }.value }
        catch { launchedHelper = false; throw error }
#else
        if service == nil { service = ReadingService(options: options); Task { await service?.tick() } }
        return await service!.handle(request)
#endif
    }
    private func apply(_ reply: ServiceReply, generation: UInt64) -> Bool {
        let previousGeneration = accountGeneration
        // A signed-out reply can retain the previous account's read-only cache.
        // Treat loss of mutation permission as ending that account session too.
        let activeAccount = reply.canMutate ? reply.accountID : nil
        guard accountSession.accept(accountID: activeAccount, generation: generation) else { return false }
        if previousGeneration != accountGeneration { clearUndo(); clearContent(); conversations = [] }
        if !reply.canMutate { clearContent() }
        categories = reply.categories; assignments = reply.assignments
        items = reply.items; collectionStatus = reply.collectionStatus; syncStatus = reply.syncStatus
        selectedConversationID = reply.selectedConversationID; canMutate = reply.canMutate
        if let error = reply.error { errorMessage = error }
        return true
    }
    func refresh() async {
        guard !refreshing else { return }
        refreshing = true; defer { refreshing = false }
        let generation = accountGeneration
        do { let reply = try await request(ServiceRequest(command: "snapshot")); if apply(reply, generation: generation) { errorMessage = reply.error } }
        catch { guard generation == accountGeneration else { return }; errorMessage = "The collector is unavailable. Retry or reopen Later. Saved links remain on disk." }
    }
    func setCategory(id: String = UUID().uuidString, name: String, color: String? = nil, expectedGeneration: UInt64) async {
        await mutateCategory(ServiceRequest(command: "setCategory", categoryID: id, categoryName: name, categoryColor: color), expectedGeneration: expectedGeneration)
    }
    func deleteCategory(_ category: Category, expectedGeneration: UInt64) async {
        await mutateCategory(ServiceRequest(command: "deleteCategory", categoryID: category.id), expectedGeneration: expectedGeneration)
    }
    func assignCategory(_ category: Category, to item: LibraryItem, assigned: Bool, expectedGeneration: UInt64) async {
        await mutateCategory(ServiceRequest(command: "assignCategory", url: item.url, categoryID: category.id, assigned: assigned), expectedGeneration: expectedGeneration)
    }
    private func mutateCategory(_ command: ServiceRequest, expectedGeneration: UInt64) async {
        guard expectedGeneration == accountGeneration, !isBusy, canMutate else { return }
        isBusy = true; defer { isBusy = false }
        let generation = accountGeneration
        do { let reply = try await request(command); if apply(reply, generation: generation) { errorMessage = reply.error } }
        catch { guard generation == accountGeneration else { return }; errorMessage = "The category change could not be confirmed. Refresh before retrying." }
    }
    func clearContent() {
        contentSelection = UUID(); contentURL = nil; content = nil
    }
    func loadContent(for item: LibraryItem, refresh: Bool = false, expectedGeneration: UInt64) async {
        guard expectedGeneration == accountGeneration, !Task.isCancelled else { return }
        let selection = UUID()
        contentSelection = selection
        if contentURL != item.url { content = nil }
        contentURL = item.url
        let capturedAccount = accountID
        let generation = accountGeneration
        guard let capturedAccount else { return }
        for attempt in 0..<90 {
            do {
                let reply = try await request(ServiceRequest(command: refresh && attempt == 0 ? "refreshContent" : "content", url: item.url))
                guard !Task.isCancelled, generation == accountGeneration, selection == contentSelection, capturedAccount == accountID,
                      reply.accountID == capturedAccount else { return }
                guard let value = reply.content, value.url == item.url, value.accountID == capturedAccount else {
                    content = ContentReply(accountID: capturedAccount, url: item.url, snapshot: content?.snapshot,
                        fetch: ContentFetch(url: item.url, status: content?.snapshot == nil ? .failure : .stale,
                            message: reply.error ?? "The collector cannot provide content. Reopen Later and retry."))
                    return
                }
                content = value
                if reply.content?.fetch?.status != .loading { return }
                try await Task.sleep(for: .milliseconds(500))
            } catch {
                guard generation == accountGeneration, selection == contentSelection, !Task.isCancelled else { return }
                content = ContentReply(accountID: capturedAccount, url: item.url, snapshot: content?.snapshot,
                    fetch: ContentFetch(url: item.url, status: content?.snapshot == nil ? .failure : .stale,
                        message: "Content is unavailable. Retry when the collector is connected."))
                return
            }
        }
        guard generation == accountGeneration, selection == contentSelection, capturedAccount == accountID else { return }
        content = ContentReply(accountID: capturedAccount, url: item.url, snapshot: content?.snapshot,
            fetch: ContentFetch(url: item.url, status: content?.snapshot == nil ? .failure : .stale,
                message: "Content is taking too long. Retry shortly or open the original."))
    }
    func decide(_ item: LibraryItem, state: ReadingState, expectedGeneration: UInt64) async {
        guard expectedGeneration == accountGeneration, !isBusy, canMutate else { return }
        isBusy = true; defer { isBusy = false }
        let generation = accountGeneration
        do {
            let reply = try await request(ServiceRequest(command: "decide", url: item.url, occurrenceID: item.occurrenceID, state: state))
            guard apply(reply, generation: generation) else { return }
            if reply.error == nil { undoEventID = reply.eventID; undoMessage = state == .read ? "Marked read" : state == .dismissed ? "Dismissed" : "Restored to unread"; errorMessage = nil }
        } catch { guard generation == accountGeneration else { return }; errorMessage = "The decision could not be confirmed. Refresh before retrying." }
    }
    func undo(expectedGeneration: UInt64) async {
        guard expectedGeneration == accountGeneration, canMutate, let id = undoEventID else { return }
        let generation = accountGeneration
        do {
            let reply = try await request(ServiceRequest(command: "undo", eventID: id))
            guard apply(reply, generation: generation) else { return }
            if reply.error == nil { clearUndo() }
        } catch { guard generation == accountGeneration else { return }; errorMessage = "Undo could not be confirmed. Try again." }
    }
    func clearUndo() { undoEventID = nil; undoMessage = nil }
    private func perform(_ command: String, conversationID: String? = nil) async {
        guard !isBusy else { return }
        isBusy = true
        if command == "collect" || command == "selectConversation" { collectionActivity = "Checking selected conversation…" }
        if command == "import" { collectionActivity = "Importing previous month…" }
        defer { isBusy = false; collectionActivity = nil }
        let generation = accountGeneration
        do {
            let reply = try await request(ServiceRequest(command: command, conversationID: conversationID))
            guard apply(reply, generation: generation) else { return }
            if command == "conversations" { conversations = reply.conversations }
            if reply.error == nil { errorMessage = nil }
        } catch { guard generation == accountGeneration else { return }; errorMessage = "The operation could not be confirmed. Retry when the collector is available." }
    }
    func importPreviousMonth() async { await perform("import") }
    func collectNow() async { await perform("collect") }
    func loadConversations() async { await perform("conversations") }
    func selectConversation(_ id: String) async { await perform("selectConversation", conversationID: id) }
    func seedDemo() async { await perform("seed") }
    func simulateFailure() async { await perform("failure") }
    func enableBackground() async {
#if os(macOS)
        guard !isDemo else { errorMessage = "Demo collection stays local. Open the normal app to register its collector."; return }
        do {
            let agent = SMAppService.agent(plistName: "com.sethkvam.Later.collector.plist")
            if agent.status != .enabled { try agent.register() }
            if agent.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems(); errorMessage = "Allow Later in Login Items to enable background collection." }
            else {
                // Let launchd replace the directly launched instance after it releases its writer lock.
                _ = try? await request(ServiceRequest(command: "handoff"))
                launchedHelper = false
                errorMessage = nil
            }
        } catch { errorMessage = "Background registration failed. Install Later in Applications and allow it in Login Items." }
#endif
    }
    func open(_ item: LibraryItem) {
        guard let url = URL(string: item.url) else { return }
#if os(macOS)
        if !NSWorkspace.shared.open(url) { errorMessage = "The website could not be opened." }
#else
        UIApplication.shared.open(url) { [weak self] success in if !success { self?.errorMessage = "The website could not be opened." } }
#endif
    }
}
