import Foundation

/// Mac-local data, deliberately not a ReadingEvent or part of its cloud outbox.
public struct LocalTextLibrary: Codable, Equatable, Sendable {
    public var records: [LocalTextRecord] = []
    public var decisions: [LocalTextDecision] = []
    public var undos: [String: String] = [:] // request ID -> decision ID
    public init() {}

    @discardableResult public mutating func insert(sourceMessageID: String, position: Int, body: String, date: Date) -> Bool {
        let id = "local-text:" + OpaqueIdentity.hash("reading-text-v1\u{0}" + sourceMessageID + "\u{0}" + String(position))
        guard !records.contains(where: { $0.id == id }) else { return false }
        records.append(LocalTextRecord(id: id, sourceMessageID: sourceMessageID, position: position, body: body, date: date))
        return true
    }
    public var items: [LibraryItem] {
        let canceled = Set(undos.values)
        return records.map { record in
            let state = decisions.last { $0.itemID == record.id && !canceled.contains($0.id) }?.state ?? .unread
            var item = LibraryItem(url: record.id, occurrenceID: record.id, latestDate: record.date, state: state)
            item.textBody = record.body; item.sourceMessageID = record.sourceMessageID; item.linePosition = record.position
            return item
        }.sorted(by: LibraryProjection.newestFirst)
    }
}
public struct LocalTextRecord: Codable, Equatable, Sendable {
    public let id: String
    public let sourceMessageID: String
    public let position: Int
    public let body: String
    public let date: Date
}
public struct LocalTextDecision: Codable, Equatable, Sendable {
    public let id: String
    public let itemID: String
    public let state: ReadingState
}
public struct MessageTextLine: Equatable, Sendable {
    public let position: Int
    public let body: String
    public static func split(_ text: String) -> [MessageTextLine] {
        var lines: [MessageTextLine] = []
        var position = 0
        text.enumerateSubstrings(in: text.startIndex..., options: .byLines) { line, _, _, _ in
            defer { position += 1 }
            let body = (line ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty { lines.append(Self(position: position, body: body)) }
        }
        return lines
    }
}

extension LibraryStore {
    public func decideText(id: String, state: ReadingState, requestID: String = UUID().uuidString) throws -> String {
        try transaction { snapshot in
            var texts = snapshot.localTexts ?? LocalTextLibrary()
            guard texts.records.contains(where: { $0.id == id }) else { throw LibraryError.missingOccurrence }
            guard snapshot.events.allSatisfy({ $0.id != requestID }), texts.undos[requestID] == nil else { throw LibraryError.conflictingEvent }
            if let previous = texts.decisions.first(where: { $0.id == requestID }) {
                guard previous.itemID == id, previous.state == state else { throw LibraryError.conflictingEvent }
                return previous.id
            }
            texts.decisions.append(LocalTextDecision(id: requestID, itemID: id, state: state))
            snapshot.localTexts = texts
            return requestID
        }
    }
    public func undoText(eventID: String, requestID: String = UUID().uuidString) throws -> String {
        try transaction { snapshot in
            var texts = snapshot.localTexts ?? LocalTextLibrary()
            guard texts.decisions.contains(where: { $0.id == eventID }) else { throw LibraryError.missingDecision }
            guard snapshot.events.allSatisfy({ $0.id != requestID }), texts.decisions.allSatisfy({ $0.id != requestID }) else { throw LibraryError.conflictingEvent }
            if let previous = texts.undos[requestID], previous != eventID { throw LibraryError.conflictingEvent }
            texts.undos[requestID] = eventID
            snapshot.localTexts = texts
            return requestID
        }
    }
}
