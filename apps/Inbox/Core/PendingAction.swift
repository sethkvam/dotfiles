import Foundation

public struct PendingAction: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let itemID: String?
    public let revision: Int?
    public let changes: ItemChanges
    public var problem: String?

    public init(id: UUID = UUID(), itemID: String? = nil, revision: Int? = nil, changes: ItemChanges) {
        self.id = id; self.itemID = itemID; self.revision = revision; self.changes = changes
    }

    public var path: String { itemID.map { "/api/items/\($0)/edit" } ?? "/api/items" }
    public func body() throws -> Data {
        var fields = try JSONSerialization.jsonObject(with: JSONEncoder().encode(changes)) as? [String: Any] ?? [:]
        if itemID != nil { fields = ["revision": revision as Any, "changes": fields] }
        fields["request_id"] = id.uuidString.lowercased()
        return try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
    }
}
