import Foundation

public struct ItemChanges: Codable, Equatable, Sendable {
    public var title: String?
    public var notes: String?
    public var workflow: String?
    public var labels: [String]?
    public var urls: [String]?
    public var state: String?

    public init(title: String? = nil, notes: String? = nil, workflow: String? = nil,
                labels: [String]? = nil, urls: [String]? = nil, state: String? = nil) {
        self.title = title; self.notes = notes; self.workflow = workflow
        self.labels = labels; self.urls = urls; self.state = state
    }

    public func validate(capture: Bool) throws {
        if capture && (title == nil || workflow == nil) { throw DeliveryError.invalidDraft }
        if let title, title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title.unicodeScalars.count > 240 { throw DeliveryError.invalidDraft }
        if let notes, notes.unicodeScalars.count > 32_000 { throw DeliveryError.invalidDraft }
        if let workflow, !["inbox", "explore", "implement"].contains(workflow) { throw DeliveryError.invalidDraft }
        if let labels, labels.count > 20 || labels.contains(where: { $0.isEmpty || $0.unicodeScalars.count > 80 }) { throw DeliveryError.invalidDraft }
        if let urls, urls.count > 32 || urls.contains(where: { value in
            guard let url = URL(string: value), let scheme = url.scheme, ["http", "https"].contains(scheme), url.host != nil else { return true }
            return value.unicodeScalars.count > 2048
        }) { throw DeliveryError.invalidDraft }
        if let state, !["active", "done", "archived"].contains(state) { throw DeliveryError.invalidDraft }
    }
}
