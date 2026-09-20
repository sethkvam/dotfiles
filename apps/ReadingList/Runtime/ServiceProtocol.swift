import Foundation

struct ConversationChoice: Codable, Identifiable, Sendable { var id: String; var title: String }
struct ServiceRequest: Codable, Sendable {
    var command: String
    var requestID: String = UUID().uuidString
    var expectedAccountID: String?
    var url: String?
    var occurrenceID: String?
    var state: ReadingState?
    var eventID: String?
    var conversationID: String?
    var categoryID: String?
    var categoryName: String?
    var categoryParentID: String?
    var categoryColor: String?
    var assigned: Bool?
    var text: String?
    var notes: String?
    var expectedNotes: String?
    var allowsCellular: Bool?
    var summarySettings: SummarySettings?
    var apiKey: String?
}
struct ServiceReply: Codable, Sendable {
    var summaryUsage: SummaryUsage?
    var categories: [Category] = []
    var assignments: [ItemCategory] = []
    var notes: String?
    var createdItemID: String?
    var content: ContentReply?
    var downloads: DownloadSummary?
    var items: [LibraryItem] = []
    var collectionStatus = "Collection has not been set up"
    var syncStatus = "Saved on this device · iCloud is not configured"
    var error: String?
    var eventID: String?
    var conversations: [ConversationChoice] = []
    var selectedConversationID: String?
    var canMutate = true
    var accountID: String = "local"
}
struct LaunchOptions: Sendable {
    let demo: Bool
    let empty: Bool
    let failure: Bool
    let cloudFixture: Bool
    let readerScenario: String
    let publicReaderDemo: Bool
    let root: URL
    let cloudContainer: String?
    let summaryRoot: URL
    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        demo = arguments.contains("--demo")
        readerScenario = arguments.contains("--reader-unavailable") ? "unavailable" : (arguments.contains("--reader-refresh-failure") ? "refreshFailure" : "ready")
        publicReaderDemo = arguments.contains("--demo") && arguments.contains("--public-reader-demo")
        empty = arguments.contains("--empty-demo")
        failure = arguments.contains("--failure-demo")
        let test = arguments.contains("--ui-testing")
        let configured = Bundle.main.object(forInfoDictionaryKey: "ReadingCloudContainer") as? String
        cloudContainer = !demo && configured?.hasPrefix("iCloud.") == true ? configured : nil
        cloudFixture = cloudContainer != nil && arguments.contains("--cloud-fixture")
        if let index = arguments.firstIndex(of: "--root"), arguments.indices.contains(index + 1) {
            root = URL(fileURLWithPath: arguments[index + 1])
        } else if test {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("Later-UI-\(UUID().uuidString)")
        } else {
            root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent(demo ? "LaterDemo" : (cloudContainer == nil ? "LaterLocal" : "LaterCloud"), isDirectory: true)
        }
        if let index = arguments.firstIndex(of: "--summary-root"), arguments.indices.contains(index + 1) {
            summaryRoot = URL(fileURLWithPath: arguments[index + 1])
        } else if demo || test || arguments.contains("--root") {
            summaryRoot = root.appendingPathComponent("summaries")
        } else {
            summaryRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LaterSummaries")
        }
    }
}
