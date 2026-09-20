import Foundation
import CryptoKit

public struct CollectionReport: Codable, Equatable, Sendable {
    public let scannedMessages: Int
    public let sentMessages: Int
    public let foundLinks: Int
    public let newOccurrences: Int
    public var newTexts: Int = 0
    public let pendingDecodes: Int
    public let floor: Date

    public func status(at date: Date) -> String {
        let range = "since \(floor.formatted(date: .abbreviated, time: .omitted))"
        let time = date.formatted(date: .omitted, time: .shortened)
        if scannedMessages == 0 {
            return "No messages \(range) · checked \(time). Check the selected conversation or import an earlier month."
        }
        let counts = "\(scannedMessages) \(scannedMessages == 1 ? "message" : "messages") · \(sentMessages) sent by you · \(foundLinks) \(foundLinks == 1 ? "link" : "links") found"
        let added = "\(newOccurrences) new \(newOccurrences == 1 ? "link" : "links") · \(newTexts) new \(newTexts == 1 ? "text" : "texts")"
        let retry = pendingDecodes > 0 ? " · \(pendingDecodes) not fully decoded (retried each collection)" : ""
        let hint = sentMessages == 0 ? ". Check that this is the conversation you send links to." : ""
        return "\(added) · \(counts) \(range) · checked \(time)\(retry)\(hint)"
    }
}

/// Source reads and decoding are transient; one local commit includes receipts,
/// occurrences, durable cloud work and the admitted date boundary.
public final class CollectorPipeline {
    private let source: any MessagesSource
    private let store: LibraryStore
    private let decoder = MessageLinkDecoder()
    public init(source: any MessagesSource, store: LibraryStore) { self.source = source; self.store = store }

    public func collect(now: Date = Date()) throws -> CollectionReport {
        try reconcile(now: now, extendingHistory: false)
    }

    public func importPreviousMonth(now: Date = Date()) throws -> CollectionReport {
        try reconcile(now: now, extendingHistory: true)
    }

    private var prefix: String { "collector." + OpaqueIdentity.hash(source.conversationID) + "." }

    private func reconcile(now: Date, extendingHistory: Bool) throws -> CollectionReport {
        let prior = try store.snapshot()
        var floor = prior.local[prefix + "floor"].flatMap(Double.init).map(Date.init(timeIntervalSince1970:))
            ?? now.addingTimeInterval(-14 * 24 * 60 * 60)
        if extendingHistory {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0)!
            floor = calendar.date(byAdding: .month, value: -1, to: floor)!
        }
        guard now >= floor else { throw MessagesSourceError.readFailed }
        // Always scan the entire admitted range. A high-water timestamp alone
        // misses old rows arriving late and body updates to existing rows.
        let rows = try source.messages(in: DateInterval(start: floor, end: now))
        let decoded = rows.filter(\.isFromMe).map { ($0, decoder.decode($0)) }
        return try store.transaction { snapshot in
            let saltKey = "collector.sourceSalt"
            let salt = snapshot.local[saltKey] ?? UUID().uuidString
            snapshot.local[saltKey] = salt
            var newOccurrences = 0
            var newTexts = 0
            var pending = 0
            var localTexts = snapshot.localTexts ?? LocalTextLibrary()
            var knownEventIDs = Set(snapshot.events.map(\.id))
            for (row, result) in decoded {
                // Account identity survives a fresh local store. Source GUIDs
                // survive Messages chat/ROWID migrations. Neither is uploaded.
                let occurrenceKey = SymmetricKey(data: Data(snapshot.accountID.utf8))
                let occurrence = HMAC<SHA256>.authenticationCode(
                    for: Data(("reading-source-occurrence-v1\u{0}" + row.id).utf8), using: occurrenceKey)
                    .map { String(format: "%02x", $0) }.joined()
                // Salted fingerprint records body changes without preserving text
                // or exposing an unsalted dictionary-testable body digest.
                let fingerprint = fingerprint(row, salt: salt)
                for url in result.urls {
                    let id = OpaqueIdentity.hash("reading-occurrence\u{0}" + occurrence + "\u{0}" + url)
                    guard !knownEventIDs.contains(id) else { continue }
                    // Immutable source events must be identical after reinstall,
                    // independent of a collector's device ID or Lamport history.
                    // Millisecond precision avoids floating Date/SQLite/JSON
                    // conversion differences while retaining the source date.
                    let stableDate = Date(timeIntervalSince1970: (row.date.timeIntervalSince1970 * 1000).rounded() / 1000)
                    let event = ReadingEvent(id: id, url: url, kind: .occurrence, occurrenceID: occurrence,
                        occurredAt: stableDate, clock: 0, deviceID: "messages-collector-v1")
                    try snapshot.insert(event, enqueue: true)
                    knownEventIDs.insert(id)
                    newOccurrences += 1
                }
                for line in result.textLines {
                    if localTexts.insert(sourceMessageID: occurrence, position: line.position, body: line.body, date: row.date) { newTexts += 1 }
                }
                let receipt = prefix + "receipt." + occurrence
                snapshot.local[receipt] = "v1:" + fingerprint + (result.needsRetry ? ":retry" : ":decoded")
                if result.needsRetry { pending += 1 }
            }
            if !localTexts.records.isEmpty { snapshot.localTexts = localTexts }
            // Mirror rows never originate intent and never consume an outbound
            // receipt. Two sent GUIDs always create separate occurrences.
            let existingFloor = snapshot.local[prefix + "floor"].flatMap(Double.init) ?? floor.timeIntervalSince1970
            snapshot.local[prefix + "floor"] = String(min(existingFloor, floor.timeIntervalSince1970))
            snapshot.local[prefix + "checkpoint"] = String(now.timeIntervalSince1970)
            snapshot.local[prefix + "pendingDecodes"] = String(pending)
            var report = CollectionReport(scannedMessages: rows.count, sentMessages: decoded.count,
                foundLinks: decoded.reduce(0) { $0 + $1.1.urls.count }, newOccurrences: newOccurrences,
                pendingDecodes: pending, floor: Date(timeIntervalSince1970: min(existingFloor, floor.timeIntervalSince1970)))
            report.newTexts = newTexts
            // The visible outcome commits with its receipts, links and scan boundary.
            snapshot.local["collection.status"] = report.status(at: now)
            snapshot.local["collection.lastSuccess"] = String(now.timeIntervalSince1970)
            return report
        }
    }

    private func fingerprint(_ row: SourceMessage, salt: String) -> String {
        // Length-prefix components so embedded delimiters cannot alias fields.
        let components = [salt, row.text ?? "", row.attributedBody?.base64EncodedString() ?? "",
                          row.richLinkPayload?.base64EncodedString() ?? ""]
        return OpaqueIdentity.hash(components.map { "\($0.utf8.count):\($0)" }.joined())
    }
}
