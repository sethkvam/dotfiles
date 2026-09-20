import Foundation

extension StoreSnapshot {
    public func notes(for itemID: String) -> String {
        local["item.notes." + OpaqueIdentity.hash(itemID)] ?? ""
    }
    mutating func setNotes(_ notes: String, for itemID: String) {
        let key = "item.notes." + OpaqueIdentity.hash(itemID)
        local[key] = notes.isEmpty ? nil : notes
    }
    func containsItem(_ id: String) -> Bool {
        events.contains { $0.kind == .occurrence && $0.url == id }
            || localTexts?.records.contains { $0.id == id } == true
    }
}

extension LibraryStore {
    public func notes(for itemID: String) throws -> String {
        let state = try snapshot()
        guard state.containsItem(itemID) else { throw LibraryError.missingOccurrence }
        return state.notes(for: itemID)
    }

    public func saveNotes(_ notes: String, for itemID: String, replacing expected: String) throws {
        try transaction { state in
            guard state.containsItem(itemID) else { throw LibraryError.missingOccurrence }
            let current = state.notes(for: itemID)
            // A repeated save is harmless, but an old editor must not overwrite a newer save.
            guard current == expected || current == notes else { throw LibraryError.notesConflict }
            state.setNotes(notes, for: itemID)
        }
    }

    /// The request ID is held by the creation sheet across transport retries.
    /// New sheets use new IDs, so intentionally creating the same item is a new occurrence.
    public func createItem(url: String?, text: String?, notes: String, requestID: String, now: Date = Date()) throws -> String {
        guard UUID(uuidString: requestID) != nil, (url != nil) != (text != nil) else { throw LibraryError.invalidEvent }
        return try transaction { state in
            if let url {
                guard state.localTexts?.records.contains(where: { $0.sourceMessageID == "manual:" + requestID }) != true else { throw LibraryError.conflictingEvent }
                let cleaned = url.trimmingCharacters(in: .whitespacesAndNewlines)
                if let previous = state.events.first(where: { $0.id == requestID }) {
                    guard previous.kind == .occurrence, previous.occurrenceID == requestID, previous.url == cleaned else { throw LibraryError.conflictingEvent }
                    return cleaned // Replaying creation must not overwrite later notes or decisions.
                }
                guard state.clock < Int64.max else { throw LibraryError.clockExhausted }
                let event = ReadingEvent(id: requestID, url: cleaned, kind: .occurrence, occurrenceID: requestID,
                                         occurredAt: now, clock: state.clock + 1, deviceID: state.deviceID)
                try state.insert(event, enqueue: true)
                // Notes belong to the grouped link, and survive an intentional resend.
                if !notes.isEmpty {
                    let prior = state.notes(for: cleaned)
                    state.setNotes(prior.isEmpty ? notes : prior + "\n\n" + notes, for: cleaned)
                }
                return cleaned
            }
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw LibraryError.invalidEvent }
            guard !state.events.contains(where: { $0.id == requestID }) else { throw LibraryError.conflictingEvent }
            let source = "manual:" + requestID
            var texts = state.localTexts ?? LocalTextLibrary()
            if let previous = texts.records.first(where: { $0.sourceMessageID == source }) {
                guard previous.body == text else { throw LibraryError.conflictingEvent }
                return previous.id
            }
            texts.insert(sourceMessageID: source, position: 0, body: text, date: now)
            let id = texts.records.last!.id
            state.localTexts = texts
            state.setNotes(notes, for: id)
            return id
        }
    }
}
