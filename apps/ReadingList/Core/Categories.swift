import Foundation

public struct Category: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var parentID: String?
    public var color: String?
    public static let colors = ["green", "blue", "orange", "purple", "gray"]
    public init(id: String, name: String, color: String? = nil, parentID: String? = nil) { self.parentID = parentID; self.id = id; self.name = name; self.color = color }
}
public struct ItemCategory: Codable, Equatable, Hashable, Sendable {
    public var url: String
    public var categoryID: String
    public init(url: String, categoryID: String) { self.url = url; self.categoryID = categoryID }
}
public enum CategoryProjection {
    public static func categories(events: [ReadingEvent]) -> [Category] {
        let deleted = Set(events.filter { $0.kind == .categoryDeletion }.compactMap(\.categoryID))
        let definitions = events.filter { $0.kind == .categoryDefinition }
        let raw: [Category] = Dictionary(grouping: definitions, by: { $0.categoryID ?? "" }).compactMap { id, values in
            guard !deleted.contains(id), let newest = values.max(by: LibraryProjection.ordered), let name = newest.categoryName else { return nil }
            return Category(id: id, name: name, color: newest.categoryColor, parentID: newest.categoryParentID)
        }.sorted { $0.name == $1.name ? $0.id < $1.id : $0.name < $1.name }
        let byID = Dictionary(uniqueKeysWithValues: raw.map { ($0.id, $0) })
        return raw.map { category in
            var value = category
            if let parent = value.parentID, byID[parent] == nil { value.parentID = nil }
            // Clear each cycle member's edge, independently of delivery order.
            var seen = Set<String>(), cursor = category.parentID
            while let id = cursor, seen.insert(id).inserted {
                if id == category.id { value.parentID = nil; break }
                cursor = byID[id]?.parentID
            }
            return value
        }
    }
    public static func descendantIDs(of id: String, in categories: [Category]) -> Set<String> {
        var result: Set<String> = [id]
        var pending = [id]
        while let parent = pending.popLast() {
            for child in categories where child.parentID == parent {
                if result.insert(child.id).inserted { pending.append(child.id) }
            }
        }
        return result
    }
    public static func path(for category: Category, in categories: [Category]) -> String {
        let byID = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        var names = [category.name], seen: Set<String> = [category.id], parent = category.parentID
        while let id = parent, seen.insert(id).inserted, let value = byID[id] {
            names.insert(value.name, at: 0); parent = value.parentID
        }
        return names.joined(separator: " › ")
    }
    public static func assignments(events: [ReadingEvent]) -> [ItemCategory] {
        let active = Set(categories(events: events).map(\.id))
        let knownURLs = Set(events.filter { $0.kind == .occurrence }.map(\.url))
        let changes = events.filter { $0.kind == .categoryAssignment }
        return Dictionary(grouping: changes, by: { ItemCategory(url: $0.url, categoryID: $0.categoryID ?? "") }).compactMap { pair, values in
            guard knownURLs.contains(pair.url), active.contains(pair.categoryID),
                  values.max(by: LibraryProjection.ordered)?.assigned == true else { return nil }
            return pair
        }.sorted { $0.url == $1.url ? $0.categoryID < $1.categoryID : $0.url < $1.url }
    }
}

extension LibraryStore {
    @discardableResult public func setCategory(id: String, name: String, color: String? = nil, parentID: String? = nil,
                                               requestID: String = UUID().uuidString) throws -> ReadingEvent {
        try categoryEvent(kind: .categoryDefinition, id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines), color: color, parentID: parentID, requestID: requestID)
    }
    @discardableResult public func deleteCategory(id: String, requestID: String = UUID().uuidString) throws -> ReadingEvent {
        try categoryEvent(kind: .categoryDeletion, id: id, requestID: requestID)
    }
    @discardableResult public func assignCategory(url: String, categoryID: String, assigned: Bool,
                                                 requestID: String = UUID().uuidString) throws -> ReadingEvent {
        try categoryEvent(kind: .categoryAssignment, id: categoryID, url: url, assigned: assigned, requestID: requestID)
    }
    private func categoryEvent(kind: EventKind, id: String, url: String = "", name: String? = nil,
                               color: String? = nil, parentID: String? = nil, assigned: Bool? = nil, requestID: String) throws -> ReadingEvent {
        try transaction { snapshot in
            // Replays remain acknowledgments even if a later deletion changed the projection.
            if let existing = snapshot.events.first(where: { $0.id == requestID }) {
                guard existing.kind == kind, existing.categoryID == id, existing.url == url,
                      existing.categoryParentID == parentID, existing.categoryName == name, existing.categoryColor == color, existing.assigned == assigned,
                      existing.schemaVersion == (parentID == nil ? 2 : 3), existing.deviceID == snapshot.deviceID else { throw LibraryError.conflictingEvent }
                return existing
            }
            guard !snapshot.events.contains(where: { $0.kind == .categoryDeletion && $0.categoryID == id }) else { throw LibraryError.categoryDeleted }
            if let parentID {
                let categories = CategoryProjection.categories(events: snapshot.events)
                guard categories.contains(where: { $0.id == parentID }),
                      !CategoryProjection.descendantIDs(of: id, in: categories).contains(parentID) else { throw LibraryError.invalidEvent }
            }
            if kind != .categoryDefinition {
                guard CategoryProjection.categories(events: snapshot.events).contains(where: { $0.id == id }) else { throw LibraryError.invalidEvent }
            }
            if kind == .categoryAssignment {
                guard snapshot.events.contains(where: { $0.kind == .occurrence && $0.url == url }) else { throw LibraryError.missingOccurrence }
            }
            guard snapshot.clock < Int64.max else { throw LibraryError.clockExhausted }
            let event = ReadingEvent(id: requestID, url: url, kind: kind, occurrenceID: "", occurredAt: Date(),
                clock: snapshot.clock + 1, deviceID: snapshot.deviceID, schemaVersion: parentID == nil ? 2 : 3, categoryID: id,
                categoryName: name, categoryColor: color, categoryParentID: parentID, assigned: assigned)
            try snapshot.insert(event, enqueue: true)
            return event
        }
    }
}
