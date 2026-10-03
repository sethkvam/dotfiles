import Foundation
struct WatchPacket: Codable {
    var action: PendingAction?
    var receiptID: UUID?
    var receipt: InboxItem?
    var items: [InboxItem]?
    var date: Date?
    var refresh: Bool?
    var rejectedID: UUID?
    var problem: String?
}

extension InboxItem {
    var watchSummary: InboxItem {
        var copy = self
        copy.notes = ""; copy.urls = []; copy.labels = []
        return copy
    }
}
