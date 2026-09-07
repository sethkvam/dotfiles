import Foundation

public struct LocalState: Codable, Sendable {
    public var origin = ""
    public var items: [InboxItem] = []
    public var pending: [PendingAction] = []
    public var receipts: [String: InboxItem] = [:]
    public var completedRequests: [String: PendingAction] = [:]
    public var rejections: [String: String] = [:]
    public var lastRefresh: Date?
    public init() {}
}
