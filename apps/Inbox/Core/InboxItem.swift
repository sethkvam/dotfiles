import Foundation

public struct InboxItem: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var notes: String
    public var workflow: String
    public var labels: [String]
    public var urls: [String]
    public var state: String
    public var revision: Int
    public var updated_at: String
    public var captured_at: String? = nil
}
