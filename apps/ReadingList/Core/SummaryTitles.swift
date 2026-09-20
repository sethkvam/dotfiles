import Foundation

public enum SummaryTitleKind: String, Codable, Sendable { case generated, edited, regenerate, unavailable }
public struct SummaryTitle: Codable, Equatable, Sendable {
    public var kind: SummaryTitleKind
    public var text: String?
    /// The explicit edit/regeneration this result answers; nil means initial generation.
    public var ownerID: String?
    public init(kind: SummaryTitleKind, text: String? = nil, ownerID: String? = nil) {
        self.kind = kind; self.text = text; self.ownerID = ownerID
    }
    public func validate() throws {
        guard (ownerID?.utf8.count ?? 0) <= 256 else { throw LibraryError.invalidEvent }
        if let text { guard SummaryTitle.validText(text) else { throw LibraryError.invalidEvent } }
        switch kind {
        case .edited: guard text != nil, ownerID == nil else { throw LibraryError.invalidEvent }
        case .generated: guard let text, Self.validGeneratedText(text) else { throw LibraryError.invalidEvent }
        case .regenerate: guard ownerID == nil else { throw LibraryError.invalidEvent }
        case .unavailable: guard text == nil else { throw LibraryError.invalidEvent }
        }
    }
    public static func validText(_ text: String) -> Bool {
        !text.isEmpty && text == text.trimmingCharacters(in: .whitespacesAndNewlines) && text.count <= 180 &&
        !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) &&
        !text.contains("<") && !text.contains(">")
    }
    public static func validGeneratedText(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace).count
        return validText(text) && (8...14).contains(words) && !text.contains("http") && !text.contains("**") && !text.hasPrefix("#")
    }
}
public struct SummaryTitleProjection: Equatable, Sendable {
    public var text: String?
    public var ownerID: String?
    public var resultID: String?
    public var unavailable = false
    public var needsGeneration = true
    public var acceptsGeneration: Bool { needsGeneration || (unavailable && text == nil) }
    public static func read(url: String, events: [ReadingEvent]) -> Self {
        let records = events.filter { $0.url == url && $0.kind == .summaryTitle }
        let owner = records.filter { $0.summary?.kind == .edited || $0.summary?.kind == .regenerate }.max(by: LibraryProjection.ordered)
        if owner?.summary?.kind == .edited {
            return Self(text: owner?.summary?.text, ownerID: owner?.id, resultID: owner?.id, needsGeneration: false)
        }
        let result = records.filter {
            ($0.summary?.kind == .generated || $0.summary?.kind == .unavailable) && $0.summary?.ownerID == owner?.id
        }.max(by: LibraryProjection.ordered)
        return Self(text: result?.summary?.text ?? owner?.summary?.text, ownerID: owner?.id, resultID: result?.id,
                    unavailable: result?.summary?.kind == .unavailable, needsGeneration: result == nil)
    }
}
extension LibraryStore {
    @discardableResult public func setSummary(url: String, value: SummaryTitle, requestID: String = UUID().uuidString) throws -> ReadingEvent {
        try transaction { snapshot in
            if let previous = snapshot.events.first(where: { $0.id == requestID }) {
                guard previous.url == url, previous.summary == value else { throw LibraryError.conflictingEvent }
                return previous
            }
            guard snapshot.events.contains(where: { $0.kind == .occurrence && $0.url == url }) else { throw LibraryError.missingOccurrence }
            if value.kind == .generated || value.kind == .unavailable {
                let current = SummaryTitleProjection.read(url: url, events: snapshot.events)
                guard current.ownerID == value.ownerID, current.acceptsGeneration else { throw LibraryError.staleAction }
            }
            guard snapshot.clock < Int64.max else { throw LibraryError.clockExhausted }
            let event = ReadingEvent(id: requestID, url: url, kind: .summaryTitle, occurrenceID: "", occurredAt: Date(),
                                     clock: snapshot.clock + 1, deviceID: snapshot.deviceID, schemaVersion: 4, summary: value)
            try snapshot.insert(event, enqueue: true)
            return event
        }
    }
}
