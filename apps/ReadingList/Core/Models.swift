import Foundation
import CryptoKit

public enum ReadingState: String, Codable, CaseIterable, Sendable { case unread, read, dismissed }
public enum EventKind: String, Codable, Sendable { case summaryTitle, occurrence, decision, undo, metadata, categoryDefinition, categoryDeletion, categoryAssignment }

/// The only value permitted across the cloud boundary. Source bookkeeping is separate.
public struct ReadingEvent: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var url: String
    public var kind: EventKind
    public var occurrenceID: String
    public var occurredAt: Date
    public var clock: Int64
    public var deviceID: String
    public var state: ReadingState?
    public var targetEventID: String?
    public var title: String?
    public var summary: SummaryTitle?
    public var schemaVersion: Int?
    public var categoryID: String?
    public var categoryName: String?
    public var categoryColor: String?
    public var categoryParentID: String?
    public var assigned: Bool?
    public init(id: String, url: String, kind: EventKind, occurrenceID: String,
                occurredAt: Date, clock: Int64 = 0, deviceID: String = "collector",
                state: ReadingState? = nil, targetEventID: String? = nil, title: String? = nil,
                schemaVersion: Int? = nil, categoryID: String? = nil, categoryName: String? = nil,
                categoryColor: String? = nil, categoryParentID: String? = nil, assigned: Bool? = nil, summary: SummaryTitle? = nil) {
        self.summary = summary
        self.id = id; self.url = url; self.kind = kind; self.occurrenceID = occurrenceID
        self.occurredAt = occurredAt; self.clock = clock; self.deviceID = deviceID
        self.state = state; self.targetEventID = targetEventID; self.title = title
        self.schemaVersion = schemaVersion; self.categoryID = categoryID; self.categoryName = categoryName
        self.categoryParentID = categoryParentID; self.categoryColor = categoryColor; self.assigned = assigned
    }
    public func validate() throws {
        guard !id.isEmpty, !deviceID.isEmpty, clock >= 0, occurredAt.timeIntervalSince1970.isFinite else { throw LibraryError.invalidEvent }
        if kind == .summaryTitle {
            guard schemaVersion == 4, let summary, Self.validURL(url), occurrenceID.isEmpty,
                  id.utf8.count <= 256, deviceID.utf8.count <= 256, state == nil, targetEventID == nil,
                  title == nil, categoryID == nil, categoryName == nil, categoryColor == nil,
                  categoryParentID == nil, assigned == nil else { throw LibraryError.invalidEvent }
            try summary.validate()
            return
        }
        guard summary == nil else { throw LibraryError.invalidEvent }
        if [.categoryDefinition, .categoryDeletion, .categoryAssignment].contains(kind) {
            guard schemaVersion == 2 || (schemaVersion == 3 && kind == .categoryDefinition && categoryParentID != nil) else { throw LibraryError.unsupportedVersion }
            guard id.utf8.count <= 256, deviceID.utf8.count <= 256, let categoryID, !categoryID.isEmpty, categoryID.utf8.count <= 128,
                  occurrenceID.isEmpty, state == nil, targetEventID == nil, title == nil else { throw LibraryError.invalidEvent }
            guard categoryParentID == nil || (schemaVersion == 3 && kind == .categoryDefinition &&
                categoryParentID != categoryID && !categoryParentID!.isEmpty && categoryParentID!.utf8.count <= 128) else { throw LibraryError.invalidEvent }
            switch kind {
            case .categoryDefinition:
                guard url.isEmpty, assigned == nil, let name = categoryName,
                      !name.isEmpty, name == name.trimmingCharacters(in: .whitespacesAndNewlines),
                      name.utf8.count <= 160,
                      categoryColor == nil || Category.colors.contains(categoryColor!) else { throw LibraryError.invalidEvent }
            case .categoryDeletion:
                guard url.isEmpty, categoryName == nil, categoryColor == nil, assigned == nil else { throw LibraryError.invalidEvent }
            case .categoryAssignment:
                guard Self.validURL(url), assigned != nil, categoryName == nil, categoryColor == nil else { throw LibraryError.invalidEvent }
            default: break
            }
            return
        }
        // Legacy wire payloads stay unchanged. Older clients ignore new optional
        // fields; attaching them to a legacy event would break immutable equality.
        guard categoryParentID == nil, schemaVersion == nil, categoryID == nil, categoryName == nil, categoryColor == nil, assigned == nil,
              Self.validURL(url), !occurrenceID.isEmpty, occurrenceID.count <= 256, id.count <= 256,
              (title?.count ?? 0) <= 4096 else { throw LibraryError.invalidEvent }
        switch kind {
        case .decision: guard state != nil, targetEventID == nil else { throw LibraryError.invalidEvent }
        case .undo: guard targetEventID != nil, state == nil else { throw LibraryError.invalidEvent }
        case .metadata: guard title != nil, state == nil, targetEventID == nil else { throw LibraryError.invalidEvent }
        case .occurrence: guard state == nil, targetEventID == nil else { throw LibraryError.invalidEvent }
        default: throw LibraryError.invalidEvent
        }
    }
    private static func validURL(_ value: String) -> Bool {
        guard let parsed = URL(string: value) else { return false }
        return ["http", "https"].contains(parsed.scheme?.lowercased() ?? "") && parsed.host != nil && value.utf8.count <= 16_384
    }

}

public struct LibraryItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String { url }
    public var textBody: String?
    public var sourceMessageID: String?
    public var linePosition: Int?
    public var isText: Bool { textBody != nil }
    public var url: String
    public var title: String?
    public var domain: String { isText ? "Text" : (URL(string: url)?.host ?? url) }
    public var occurrenceID: String
    public var latestDate: Date
    public var state: ReadingState
    public var summaryTitle: String?
    public var summaryUnavailable: Bool?
    public var sourceTitle: String { title.flatMap { $0.isEmpty ? nil : $0 } ?? domain }
    public var displayTitle: String { textBody ?? summaryTitle ?? sourceTitle }
    public init(url: String, title: String? = nil, occurrenceID: String, latestDate: Date, state: ReadingState = .unread) {
        self.url = url; self.title = title; self.occurrenceID = occurrenceID; self.latestDate = latestDate; self.state = state
    }
}

public enum LibraryProjection {
    public static func newestFirst(_ a: LibraryItem, _ b: LibraryItem) -> Bool {
        if a.latestDate != b.latestDate { return a.latestDate > b.latestDate }
        if let source = a.sourceMessageID, source == b.sourceMessageID {
            return (a.linePosition ?? 0) < (b.linePosition ?? 0)
        }
        return (a.sourceMessageID ?? a.id) < (b.sourceMessageID ?? b.id)
    }
    public static func ordered(_ a: ReadingEvent, _ b: ReadingEvent) -> Bool {
        if a.clock != b.clock { return a.clock < b.clock }
        if a.deviceID != b.deviceID { return a.deviceID < b.deviceID }
        return a.id < b.id
    }
    public static func items(events: [ReadingEvent]) -> [LibraryItem] {
        Dictionary(grouping: events, by: \.url).compactMap { url, records -> LibraryItem? in
            guard let latest = records.filter({ $0.kind == .occurrence }).max(by: {
                $0.occurredAt == $1.occurredAt ? $0.occurrenceID < $1.occurrenceID : $0.occurredAt < $1.occurredAt
            }) else { return nil }
            let decisions = records.filter { $0.kind == .decision && $0.occurrenceID == latest.occurrenceID }
            // A cancellation can arrive before its decision. Bind it to URL + occurrence + origin device.
            let canceled = Set(records.filter { event in
                event.kind == .undo && event.occurrenceID == latest.occurrenceID && decisions.contains {
                    $0.id == event.targetEventID && $0.deviceID == event.deviceID
                }
            }.compactMap(\.targetEventID))
            let decision = decisions.filter { !canceled.contains($0.id) }.max(by: ordered)
            let title = records.filter { $0.title != nil && ($0.kind == .metadata || $0.kind == .occurrence) }.max(by: ordered)?.title
            var item = LibraryItem(url: url, title: title, occurrenceID: latest.occurrenceID,
                                   latestDate: latest.occurredAt, state: decision?.state ?? .unread)
            let summary = SummaryTitleProjection.read(url: url, events: records)
            item.summaryTitle = summary.text
            item.summaryUnavailable = summary.unavailable
            return item
        }.sorted { $0.latestDate == $1.latestDate ? $0.url < $1.url : $0.latestDate > $1.latestDate }
    }
}
public enum OpaqueIdentity {
    public static func hash(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
public enum LibraryError: Error, LocalizedError {
    case notesConflict, invalidEvent, conflictingEvent, wrongAccount, missingOccurrence, staleAction, missingDecision, unsupportedVersion, categoryDeleted, clockExhausted, storage(String)
    public var errorDescription: String? {
        switch self {
        case .notesConflict: return "Notes changed in another editor. Copy your draft, reopen notes, and try again."
        case .invalidEvent: return "A reading record was invalid. Saved links are unchanged."
        case .conflictingEvent: return "Conflicting record identity. Sync paused to protect saved links."
        case .wrongAccount: return "This library belongs to a different account."
        case .missingOccurrence: return "This self-text is no longer available. Refresh the library."
        case .staleAction: return "A newer self-text arrived. Review the updated link before deciding."
        case .missingDecision: return "This action is no longer available to undo."
        case .unsupportedVersion: return "This library needs a newer app version."
        case .categoryDeleted: return "This category was deleted. Choose or create another category."
        case .clockExhausted: return "The library clock cannot advance. Saved records are preserved."
        case .storage: return "The library could not be saved. Check available disk space and retry."
        }
    }
}
