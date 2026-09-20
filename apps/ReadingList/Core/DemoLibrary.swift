import Foundation
public enum DemoLibrary {
    /// Explicit owner-only provisioning check. Uses the real outbox without
    /// reading Messages or copying the separate demo library into an account.
    public static func seedCloudVerification(_ store: LibraryStore) throws {
        guard store.accountID != "demo", store.accountID != "local" else { throw LibraryError.wrongAccount }
        let id = OpaqueIdentity.hash("cloud-verification-v1:" + store.accountID)
        try store.transaction { state in
            guard !state.events.contains(where: { $0.id == id }) else { return }
            try state.insert(ReadingEvent(id: id, url: "https://example.com/later-cloud-verification",
                kind: .occurrence, occurrenceID: id, occurredAt: Date(timeIntervalSince1970: 1_789_603_200),
                deviceID: "cloud-verification-fixture", title: "Private sync verification"), enqueue: true)
        }
    }

    public static func seedPublicExamples(_ store: LibraryStore) throws {
        guard store.accountID == "demo", try store.snapshot().events.isEmpty else { return }
        let urls = [
            "https://x.com/anshuc/status/2096008086901113339?s=42",
            "https://x.com/joedevon/status/2095996826596024745?s=42",
            "https://westseattleblog.com/event/dachshund-walk-on-alki/?instance_id=775218",
            "https://eatthegains.com/wprm_print/taco-bowls"
        ]
        try store.transaction { state in
            for (index, url) in urls.enumerated() {
                try state.insert(ReadingEvent(id: "public-example-\(index)", url: url, kind: .occurrence,
                    occurrenceID: "public-example-\(index)", occurredAt: Date().addingTimeInterval(Double(-index))), enqueue: false)
            }
            state.local["collection.status"] = "Public examples · collection is off"
        }
    }
    public static func seed(_ store: LibraryStore) throws {
        try store.transaction { snapshot in
            guard snapshot.accountID == "demo" else { return }
            var texts = snapshot.localTexts ?? LocalTextLibrary()
            for line in MessageTextLine.split("Buy batteries\n\nBook haircut ✂️") {
                texts.insert(sourceMessageID: "synthetic-text-message", position: line.position, body: line.body, date: Date(timeIntervalSince1970: 1_789_776_000))
            }
            snapshot.localTexts = texts
        }
        guard try store.snapshot().events.isEmpty else { return }
        let samples = [
            ("https://example.com/a-quieter-internet", "A quieter corner of the internet"),
            ("https://example.com/attention", "The things we give our attention to"),
            ("https://example.com/walking", "A field guide to walking without a plan"),
            ("https://example.com/small-tools", "Small tools, made with care"),
            ("https://example.com/reading", "How to make room for reading")
        ]
        let now = Date()
        try store.transaction { state in
            for (index, sample) in samples.enumerated() {
                let id = "demo-occurrence-\(index)"
                try state.insert(ReadingEvent(id: id, url: sample.0, kind: .occurrence, occurrenceID: id,
                                              occurredAt: now.addingTimeInterval(Double(-index * 7200)), title: sample.1), enqueue: false)
            }
            state.local["collection.status"] = "Synthetic library · collection is off"
        }
        _ = try store.decide(url: samples[4].0, occurrenceID: "demo-occurrence-4", state: .read)
    }
}
