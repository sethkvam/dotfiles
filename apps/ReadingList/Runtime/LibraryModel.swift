import Foundation
import Observation
#if os(macOS)
import AppKit
import ServiceManagement
import Security
#else
import UIKit
#endif

@MainActor @Observable final class LibraryModel {
    var items: [LibraryItem] = []
    var categories: [Category] = []
    var assignments: [ItemCategory] = []
    var content: ContentReply?
    var contentURL: String?
    var downloads = DownloadSummary()
    var summaryUsage: SummaryUsage?
    private var contentSelection = UUID()
    var collectionStatus = "Connecting to library…"
    var syncStatus = "Checking saved state…"
    var errorMessage: String?
    var undoEventID: String?
    var undoMessage: String?
    private var categoryUndo: ServiceRequest?
    var hasUndo: Bool { undoEventID != nil || categoryUndo != nil }
    var undoTitle: String { categoryUndo == nil ? "Undo" : "Undo Category Assignment" }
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
    let dragSessionID = UUID().uuidString
    var categoryDragActive = false
    private var categoryDragMonitor: Any?
    func beginCategoryDrag() {
        endCategoryDrag()
        categoryDragActive = true
        // Native drop exit clears target feedback. Escape or the next input clears
        // source bookkeeping even when the drag ends outside this window.
        categoryDragMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
            self?.endCategoryDrag()
            return event
        }
    }
    func endCategoryDrag() {
        categoryDragActive = false
        if let categoryDragMonitor { NSEvent.removeMonitor(categoryDragMonitor) }
        categoryDragMonitor = nil
    }
    private var launchedHelper = false
    private var attemptedBackgroundRepair = false
    private let hasSigningTeam = LibraryModel.signingTeamAvailable()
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
                let agent = SMAppService.agent(plistName: "com.sethkvam.Later.collector.plist")
                var registered = !options.demo && agent.status == .enabled
                if registered && !hasSigningTeam {
                    // Ad-hoc builds run the helper locally. A previously enabled
                    // login item cannot satisfy launchd's signing constraint.
                    // Remove only our unusable registration before local launch.
                    try await agent.unregister()
                    registered = false
                }
                if registered && !attemptedBackgroundRepair {
                    // Enabled means eligible to run, not reachable. Let launchd
                    // finish a normal startup before repairing stale registration
                    // after a bundled helper update. Await unregister completion
                    // before registering the current executable (SMAppService).
                    for _ in 0..<20 {
                        if await collectorResponds() { break }
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    if !(await collectorResponds()) {
                        attemptedBackgroundRepair = true
                        try await agent.unregister()
                        try agent.register()
                    }
                }
                if !registered {
                let process = Process()
                process.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/ReadingCollector")
                var args = ["--root", options.root.path, "--summary-root", options.summaryRoot.path]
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
                    // An orphaned socket pathname survives a crashed helper.
                    if await collectorResponds() { break }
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
#if os(macOS)
    private static func signingTeamAvailable() -> Bool {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let values = info as? [String: Any] else { return false }
        return values[kSecCodeInfoTeamIdentifier as String] as? String != nil
    }
    private func collectorResponds() async -> Bool {
        (try? await Task.detached { [options] in
            try LocalSocket.request(ServiceRequest(command: "snapshot"), root: options.root)
        }.value) != nil
    }
#endif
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
        if let usage = reply.summaryUsage { summaryUsage = usage }
        if let downloads = reply.downloads { self.downloads = downloads }
#if os(macOS)
        if !isDemo && !hasSigningTeam {
            collectionStatus += " · Local build: open Later after login to start collection"
        }
#endif
        selectedConversationID = reply.selectedConversationID; canMutate = reply.canMutate
        if let error = reply.error { errorMessage = error }
        return true
    }
    func refresh() async {
        guard !refreshing else { return }
        refreshing = true; defer { refreshing = false }
        let generation = accountGeneration
        do {
            let reply = try await request(ServiceRequest(command: "snapshot"))
            if apply(reply, generation: generation) {
                errorMessage = reply.error
                if let url = contentURL, let account = accountID {
                    let contentReply = try await request(ServiceRequest(command: "content", url: url))
                    if generation == accountGeneration, contentURL == url, accountID == account,
                       contentReply.accountID == account, let value = contentReply.content { content = value }
                }
            }
        }
        catch { guard generation == accountGeneration else { return }; errorMessage = "The collector is unavailable. Retry or reopen Later. Saved links remain on disk." }
    }
    func saveTitle(_ text: String, for item: LibraryItem, expectedGeneration: UInt64) async -> Bool {
        await editItem(ServiceRequest(command: "editTitle", url: item.url, text: text), expectedGeneration: expectedGeneration) != nil
    }
    func regenerateTitle(for item: LibraryItem, expectedGeneration: UInt64) async {
        _ = await editItem(ServiceRequest(command: "regenerateTitle", url: item.url), expectedGeneration: expectedGeneration)
    }
#if os(macOS)
    func configureSummaries(_ settings: SummarySettings) async -> Bool {
        await changeSummaryConfiguration(ServiceRequest(command: "summarySettings", summarySettings: settings))
    }
    func saveSummaryKey(_ key: String) async -> Bool {
        await changeSummaryConfiguration(ServiceRequest(command: "summaryKey", apiKey: key))
    }
    func removeSummaryKey() async {
        _ = await changeSummaryConfiguration(ServiceRequest(command: "removeSummaryKey"))
    }
    func retrySummaryTitles() async {
        _ = await editItem(ServiceRequest(command: "retrySummaries"), expectedGeneration: accountGeneration)
    }
    private func changeSummaryConfiguration(_ command: ServiceRequest) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true; defer { isBusy = false }
        do {
            let reply = try await request(command)
            summaryUsage = reply.summaryUsage ?? summaryUsage; errorMessage = reply.error
            return reply.error == nil
        } catch { errorMessage = "Summary settings could not be saved. Retry when the collector is available."; return false }
    }
#endif
    func loadNotes(for item: LibraryItem, expectedGeneration: UInt64) async -> String? {
        guard expectedGeneration == accountGeneration, canMutate else { return nil }
        do {
            let reply = try await request(ServiceRequest(command: "notes", url: item.id))
            guard expectedGeneration == accountGeneration, reply.accountID == accountID, reply.canMutate else { return nil }
            errorMessage = reply.error
            return reply.error == nil ? reply.notes : nil
        } catch {
            if expectedGeneration == accountGeneration { errorMessage = "Notes could not be loaded. Retry when the collector is available." }
            return nil
        }
    }
    func saveNotes(_ notes: String, for item: LibraryItem, replacing expected: String, expectedGeneration: UInt64) async -> Bool {
        let command = ServiceRequest(command: "saveNotes", url: item.id, notes: notes, expectedNotes: expected)
        return await editItem(command, expectedGeneration: expectedGeneration) != nil
    }
    func createItem(url: String?, text: String?, notes: String, requestID: String, expectedGeneration: UInt64) async -> String? {
        let command = ServiceRequest(command: "createItem", requestID: requestID, url: url, text: text, notes: notes)
        return await editItem(command, expectedGeneration: expectedGeneration)?.createdItemID
    }
    private func editItem(_ command: ServiceRequest, expectedGeneration: UInt64) async -> ServiceReply? {
        guard expectedGeneration == accountGeneration, !isBusy, canMutate else { return nil }
        isBusy = true; defer { isBusy = false }
        do {
            let reply = try await request(command)
            guard apply(reply, generation: expectedGeneration), reply.error == nil else { return nil }
            errorMessage = nil
            return reply
        } catch {
            if expectedGeneration == accountGeneration { errorMessage = "Save could not be confirmed. Your draft is still here; retry to confirm it." }
            return nil
        }
    }
    func setCategory(id: String = UUID().uuidString, name: String, color: String? = nil, parentID: String? = nil, expectedGeneration: UInt64) async {
        await mutateCategory(ServiceRequest(command: "setCategory", categoryID: id, categoryName: name, categoryParentID: parentID, categoryColor: color), expectedGeneration: expectedGeneration)
    }
    func deleteCategory(_ category: Category, expectedGeneration: UInt64) async {
        await mutateCategory(ServiceRequest(command: "deleteCategory", categoryID: category.id), expectedGeneration: expectedGeneration)
    }
    @discardableResult
    func assignCategory(_ category: Category, to item: LibraryItem, assigned: Bool, expectedGeneration: UInt64) async -> Bool {
        guard expectedGeneration == accountGeneration, !isBusy, canMutate, !item.isText,
              items.contains(where: { $0.id == item.id }),
              categories.contains(where: { $0.id == category.id }) else { return false }
        let previous = assignments.contains { $0.url == item.url && $0.categoryID == category.id }
        guard previous != assigned else { return false }
        // Publish only the persisted snapshot. A failed write leaves the prior UI state intact.
        isBusy = true; defer { isBusy = false }
        do {
            let reply = try await request(ServiceRequest(command: "assignCategory", url: item.url, categoryID: category.id, assigned: assigned))
            guard apply(reply, generation: expectedGeneration), expectedGeneration == accountGeneration, canMutate, reply.error == nil else { return false }
            clearUndo()
            categoryUndo = ServiceRequest(command: "assignCategory", url: item.url, categoryID: category.id, assigned: previous)
            undoMessage = assigned ? "Added to \(category.name)" : "Removed from \(category.name)"
            errorMessage = nil
            return true
        } catch {
            if expectedGeneration == accountGeneration { errorMessage = "Category assignment could not be confirmed. Refresh before retrying." }
            return false
        }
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
    func loadContent(for item: LibraryItem, refresh: Bool = false, download: Bool = false, expectedGeneration: UInt64) async {
        guard !item.isText, expectedGeneration == accountGeneration, !Task.isCancelled else { return }
        let selection = UUID()
        contentSelection = selection
        if contentURL != item.url { content = nil }
        contentURL = item.url
        let capturedAccount = accountID
        let generation = accountGeneration
        guard let capturedAccount else { return }
        for attempt in 0..<90 {
            do {
                let command = attempt == 0 ? (refresh ? "refreshContent" : (download ? "downloadContent" : "content")) : "content"
                let reply = try await request(ServiceRequest(command: command, url: item.url))
                guard !Task.isCancelled, generation == accountGeneration, selection == contentSelection, capturedAccount == accountID,
                      reply.accountID == capturedAccount else { return }
                guard let value = reply.content, value.url == item.url, value.accountID == capturedAccount else {
                    content = ContentReply(accountID: capturedAccount, url: item.url, snapshot: content?.snapshot,
                        fetch: ContentFetch(url: item.url, status: content?.snapshot == nil ? .failure : .stale,
                            message: reply.error ?? "The collector cannot provide content. Reopen Later and retry."))
                    return
                }
                content = value
                if let downloads = reply.downloads { self.downloads = downloads }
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
    func removeDownload(for item: LibraryItem, expectedGeneration: UInt64) async {
        guard expectedGeneration == accountGeneration, canMutate else { return }
        do {
            let reply = try await request(ServiceRequest(command: "removeContent", url: item.url))
            guard expectedGeneration == accountGeneration, reply.accountID == accountID else { return }
            content = reply.content; downloads = reply.downloads ?? downloads; errorMessage = reply.error
        } catch { if expectedGeneration == accountGeneration { errorMessage = "Download could not be removed. Try again." } }
    }
    func downloadAction(_ command: String, allowsCellular: Bool = false) async {
        guard canMutate, let account = accountID else { return }
        let generation = accountGeneration
        do {
            let reply = try await request(ServiceRequest(command: command, allowsCellular: allowsCellular))
            guard generation == accountGeneration, reply.accountID == account else { return }
            downloads = reply.downloads ?? downloads; errorMessage = reply.error
            if command == "removeAllDownloads" { content = nil }
        } catch { if generation == accountGeneration { errorMessage = "Download action could not be confirmed. Try again." } }
    }
    func decide(_ item: LibraryItem, state: ReadingState, expectedGeneration: UInt64) async {
        guard expectedGeneration == accountGeneration, !isBusy, canMutate else { return }
        isBusy = true; defer { isBusy = false }
        let generation = accountGeneration
        do {
            let reply = try await request(ServiceRequest(command: "decide", url: item.url, occurrenceID: item.occurrenceID, state: state))
            guard apply(reply, generation: generation) else { return }
            if reply.error == nil { clearUndo(); undoEventID = reply.eventID; undoMessage = state == .read ? "Marked read" : state == .dismissed ? "Dismissed" : "Restored to unread"; errorMessage = nil }
        } catch { guard generation == accountGeneration else { return }; errorMessage = "The decision could not be confirmed. Refresh before retrying." }
    }
    func undo(expectedGeneration: UInt64) async {
        guard expectedGeneration == accountGeneration, canMutate, !isBusy, hasUndo else { return }
        isBusy = true; defer { isBusy = false }
        let command = categoryUndo ?? ServiceRequest(command: "undo", eventID: undoEventID)
        let generation = accountGeneration
        do {
            let reply = try await request(command)
            guard apply(reply, generation: generation) else { return }
            if reply.error == nil { clearUndo() }
        } catch { guard generation == accountGeneration else { return }; errorMessage = "Undo could not be confirmed. Try again." }
    }
    func clearUndo() { undoEventID = nil; categoryUndo = nil; undoMessage = nil }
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
        guard hasSigningTeam else {
            errorMessage = "Login collection needs an Apple-signed app and collector. This local build starts its collector when you open Later."
            return
        }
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
        guard !item.isText, let url = URL(string: item.url) else { return }
#if os(macOS)
        if !NSWorkspace.shared.open(url) { errorMessage = "The website could not be opened." }
#else
        UIApplication.shared.open(url) { [weak self] success in if !success { self?.errorMessage = "The website could not be opened." } }
#endif
    }
}
