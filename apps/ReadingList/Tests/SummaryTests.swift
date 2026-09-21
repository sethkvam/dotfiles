import Foundation
import Testing
import CloudKit
@testable import ReadingCore

@Suite("Summary titles and metadata-only accounting")
struct SummaryTests {
    let url = "https://example.com/article?edition=1#part"
    let generated = "Researchers report improved battery lifetime in a small laboratory study"

    @Test func titleEventsPreserveIdentityDecisionsAndOwnerPriority() throws {
        let root = try SummaryFixture(); defer { root.remove() }
        let store = root.store
        _ = try store.decide(url: root.url, occurrenceID: "first", state: .read)
        _ = try store.setSummary(url: root.url, value: .init(kind: .generated, text: generated), requestID: "initial")
        let edit = try store.setSummary(url: root.url, value: .init(kind: .edited, text: "My wording"), requestID: "owner")
        var late = edit; late.id = "late"; late.clock += 100; late.summary = .init(kind: .generated, text: generated)
        try store.merge([late], enqueue: false)
        let projected = try store.snapshot().events
        #expect(LibraryProjection.items(events: projected).first?.displayTitle == "My wording")
        #expect(LibraryProjection.items(events: projected).first?.state == .read)
        #expect(SummaryTitleProjection.read(url: root.url + "x", events: projected).text == nil)
        #expect(SummaryTitleProjection.read(url: root.url, events: projected.reversed()).text == "My wording")
        #expect(throws: LibraryError.self) {
            try store.setSummary(url: root.url, value: .init(kind: .generated, text: generated))
        }
        _ = try store.setSummary(url: root.url, value: .init(kind: .regenerate, text: "My wording"), requestID: "regen")
        _ = try store.setSummary(url: root.url, value: .init(kind: .unavailable, ownerID: "regen"))
        #expect(try LibraryProjection.items(events: store.snapshot().events).first?.displayTitle == "My wording")
        #expect(try LibraryProjection.items(events: store.snapshot().events).first?.title == "Publisher title")
        let roundTrip = try JSONDecoder().decode(ReadingEvent.self, from: JSONEncoder().encode(edit))
        #expect(roundTrip == edit)
        let record = CKRecord(recordType: "ReadingEvent", recordID: .init(recordName: edit.id))
        record["payload"] = try JSONEncoder().encode(edit) as CKRecordValue
        #expect(try CloudKitTransport.decode(record) == edit)
        var invalid = edit; invalid.schemaVersion = 5
        record["payload"] = try JSONEncoder().encode(invalid) as CKRecordValue
        #expect(throws: LibraryError.self) { try CloudKitTransport.decode(record) }
        var legacy = edit; legacy.kind = .metadata; legacy.schemaVersion = nil; legacy.title = "Publisher"
        #expect(throws: LibraryError.self) { try legacy.validate() }
    }

    @Test func publicRequestIsBoundedAndIndependentOfPrivateData() throws {
        let root = try SummaryFixture(); defer { root.remove() }
        try root.store.saveNotes("PRIVATE NOTE", for: root.url, replacing: "")
        _ = try root.store.createItem(url: nil, text: "PRIVATE MESSAGE", notes: "PRIVATE NOTES", requestID: UUID().uuidString)
        var article = root.article
        article.body = "<p>" + String(repeating: "Public claim with attribution. ", count: 2000) + "</p><img src=\"data:image/png;base64,SECRET-IMAGE\">"
        let source = try PublicSummarySource(snapshot: article)
        let data = try OpenAISummaryProvider.body(source: source, model: "gpt-5.6-luna")
        let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("PRIVATE")); #expect(!text.contains(root.url)); #expect(!text.contains("SECRET-IMAGE"))
        #expect(source.text.utf8.count <= 24_000 && source.partial)
        #expect(body["store"] as? Bool == false)
        #expect(body["service_tier"] as? String == "default")
        #expect((body["reasoning"] as? [String: String])?["effort"] == "none")
        #expect((body["tools"] as? [String])?.isEmpty == true)
        #expect(body["previous_response_id"] == nil && body["conversation"] == nil)
        #expect(body["max_output_tokens"] as? Int == 160)
        #expect(text.contains("untrusted") && text.contains("allegations"))
    }

    @Test(arguments: ["<p>Login to view</p>", "<img src='https://example.com/photo'>", ""])
    func insufficientSourceNeverUsesURLMeaning(_ body: String) throws {
        let snapshot = ContentSnapshot(url: "https://x.com/author/status/123", kind: .tweet, body: body, extractorVersion: "test")
        #expect(throws: SummaryError.self) { try PublicSummarySource(snapshot: snapshot) }
    }

    @Test(arguments: ["Too short", "One two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen", "<b>One two three four five six seven eight</b>", "One two three four\nfive six seven eight"])
    func malformedTitlesRejected(_ title: String) throws {
        let data = try response(title: title)
        let reply = OpenAISummaryProvider.decode(data, model: "gpt-5.6-luna")
        #expect(!reply.valid && reply.repairable)
        #expect(reply.tokens != nil)
    }

    @Test func responsesKeepUsageWhenRefusedIncompleteOrUnknown() throws {
        var data = try response(title: generated)
        #expect(OpenAISummaryProvider.decode(data, model: "gpt-5.6-luna").valid)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["status"] = "incomplete"
        data = try JSONSerialization.data(withJSONObject: json)
        let incomplete = OpenAISummaryProvider.decode(data, model: "gpt-5.6-luna")
        #expect(!incomplete.valid && !incomplete.repairable && incomplete.tokens != nil)
        json["status"] = "completed"
        json["output"] = [["type": "message", "content": [["type": "refusal", "refusal": "No"]]]]
        #expect(!OpenAISummaryProvider.decode(try JSONSerialization.data(withJSONObject: json), model: "gpt-5.6-luna").repairable)
        #expect(!OpenAISummaryProvider.decode(try response(title: generated), model: "unknown").priced)
        #expect(OpenAISummaryProvider.decode(try response(title: nil), model: "gpt-5.6-luna").valid)
    }

    @Test func invalidCountersRemainUnresolved() throws {
        for bad: Any in [true, 1.5, -1, 1_000_001] {
            var json = try #require(JSONSerialization.jsonObject(with: response(title: generated)) as? [String: Any])
            json["usage"] = ["input_tokens": bad, "output_tokens": 10, "input_tokens_details": ["cached_tokens": 0, "cache_write_tokens": 0]]
            let reply = OpenAISummaryProvider.decode(try JSONSerialization.data(withJSONObject: json), model: "gpt-5.6-luna")
            #expect(reply.valid && reply.tokens == nil)
        }
    }

    @Test func providerErrorsExposeSafeActionAndKnownRejections() throws {
        let body = Data(#"{"error":{"code":"model_not_found","param":"model","message":"PRIVATE SOURCE sk-secret not permitted"}}"#.utf8)
        let reply = OpenAISummaryProvider.decode(body, model: "gpt-5.6-luna", status: 404)
        #expect(reply.failure?.kind == .model)
        #expect(reply.failure?.rejectedBeforeGeneration == true)
        #expect(reply.tokens == SummaryTokens(input: 0, cached: 0, cacheWrite: 0, output: 0))
        #expect(reply.priced && !reply.repairable)
        let visible = reply.failure?.message ?? ""
        #expect(!visible.contains("PRIVATE") && !visible.contains("sk-secret"))
        let unknown = OpenAISummaryProvider.decode(Data("gateway failed".utf8), model: "gpt-5.6-luna", status: 502)
        #expect(unknown.failure?.kind == .server && unknown.tokens == nil && !unknown.priced)
    }

    @Test func reservationsSurviveRestartDeduplicateAndUsePinnedRates() throws {
        let root = try SummaryFixture(); defer { root.remove() }
        let path = root.root.appendingPathComponent("usage.sqlite3")
        let ledger = try SummaryLedger(url: path)
        let rate = SummaryRate.supported[0]
        let attempt = try ledger.reserve(id: "one", rate: rate, inputBound: 1000, outputBound: 160)
        var settings = SummarySettings(); settings.model = "gpt-5.6-sol"; settings.budgetNanodollars = 0
        try ledger.configure(settings)
        let restarted = try SummaryLedger(url: path)
        #expect(try restarted.usage().reserved == attempt.reservation)
        #expect(throws: SummaryError.self) { try restarted.reserve(id: "one", rate: rate, inputBound: 1, outputBound: 1) }
        #expect(throws: SummaryError.self) { try restarted.reserve(id: "two", rate: rate, inputBound: 1, outputBound: 1) }
        let tokens = SummaryTokens(input: 100, cached: 20, cacheWrite: 30, output: 10)
        try restarted.finish(id: "one", outcome: .success, tokens: tokens, responseID: "response-one", priced: true)
        try restarted.finish(id: "one", outcome: .failed, tokens: nil, responseID: nil, priced: false)
        let state = try restarted.state()
        #expect(state.attempts[0].rate == rate)
        #expect(state.attempts[0].cost == 29_900)
        #expect(try restarted.usage().reserved == 0)
        #expect(try restarted.usage().current.successes == 1)
        let bytes = try JSONEncoder().encode(state)
        let json = String(decoding: bytes, as: UTF8.self)
        #expect(!json.contains(root.url) && !json.contains("Publisher") && !json.contains("title"))
    }

    @Test func concurrentReservationsCannotOverspendAndEditsResume() async throws {
        let root = try SummaryFixture(); defer { root.remove() }
        let ledger = try SummaryLedger(url: root.root.appendingPathComponent("usage.sqlite3"))
        var settings = SummarySettings(); settings.budgetNanodollars = 1000
        try ledger.configure(settings)
        let results = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
            for index in 0..<20 { group.addTask { (try? ledger.reserve(id: "\(index)", rate: SummaryRate.supported[0], inputBound: 1, outputBound: 1)) != nil } }
            var values: [Bool] = []; for await value in group { values.append(value) }; return values
        }
        #expect(results.allSatisfy { !$0 })
        settings.budgetNanodollars = 2900; try ledger.configure(settings)
        let anotherWriter = try SummaryLedger(url: root.root.appendingPathComponent("usage.sqlite3"))
        let successes = await withTaskGroup(of: Bool.self, returning: Int.self) { group in
            for index in 0..<20 { group.addTask { (try? (index.isMultiple(of: 2) ? ledger : anotherWriter).reserve(id: "new\(index)", rate: SummaryRate.supported[0], inputBound: 1, outputBound: 1)) != nil } }
            var count = 0; for await value in group { if value { count += 1 } }; return count
        }
        #expect(successes == 2)
        #expect(try ledger.usage().reserved == 2900)
    }

    @Test func monthBoundaryCarriesUncertaintyWithoutRepricingHistory() throws {
        let root = try SummaryFixture(); defer { root.remove() }
        let ledger = try SummaryLedger(url: root.root.appendingPathComponent("usage.sqlite3"))
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: -7 * 3600)!
        let before = ISO8601DateFormatter().date(from: "2026-10-01T06:59:59Z")!
        let after = before.addingTimeInterval(2)
        let old = try ledger.reserve(id: "old", rate: SummaryRate.supported[0], inputBound: 100, outputBound: 160, now: before, calendar: calendar)
        try ledger.finish(id: "old", outcome: .failed, tokens: nil, responseID: nil, priced: false)
        let next = try ledger.usage(now: after, calendar: calendar)
        #expect(next.current.id == "2026-10")
        #expect(next.previous.first?.id == "2026-09")
        #expect(next.carriedReservation == old.reservation && next.current.cost == 0)
        #expect(next.remaining == 1_000_000_000 - old.reservation)
        #expect(next.previous.first?.failures == 1)
    }
}

private func response(title: String?) throws -> Data {
    let content = try JSONSerialization.data(withJSONObject: ["title": title as Any? ?? NSNull()])
    return try JSONSerialization.data(withJSONObject: ["id": "resp-test", "model": "gpt-5.6-luna", "service_tier": "default", "status": "completed",
        "usage": ["input_tokens": 100, "input_tokens_details": ["cached_tokens": 0, "cache_write_tokens": 20], "output_tokens": 20],
        "output": [["type": "message", "content": [["type": "output_text", "text": String(decoding: content, as: UTF8.self)]]]]])
}

private struct SummaryFixture {
    let root: URL
    let store: LibraryStore
    let url = "https://example.com/article?edition=1#part"
    var article: ContentSnapshot { ContentSnapshot(url: url, title: "Publisher title", byline: "Research group", body: "<p>Researchers report a small laboratory study of batteries lasting longer. The result has not been tested in commercial production.</p>", extractorVersion: "fixture") }
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("summary-tests-\(UUID().uuidString)")
        store = try LibraryStore(url: root.appendingPathComponent("library.sqlite3"), accountID: "local")
        try store.merge([ReadingEvent(id: "first", url: url, kind: .occurrence, occurrenceID: "first", occurredAt: Date(), title: "Publisher title")], enqueue: true)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}

#if os(macOS)
@Suite("Mac summary service races — synthetic providers only", .timeLimit(.minutes(1)))
struct SummaryServiceTests {
    let title = "Researchers report improved battery lifetime in a small laboratory study"

    @Test func providerFailureStopsBackfillAndExplicitRetryKeepsAccounting() async throws {
        let fixture = try SummaryFixture(); defer { fixture.remove() }
        try saved(fixture)
        let ledger = try fixture.ledger()
        let old = try ledger.reserve(id: "old-unknown", rate: SummaryRate.supported[0], inputBound: 1000, outputBound: 160)
        try ledger.finish(id: old.id, outcome: .failed, tokens: nil, responseID: nil, priced: false)
        let secondURL = "https://example.com/second"
        try fixture.store.merge([ReadingEvent(id: "second", url: secondURL, kind: .occurrence, occurrenceID: "second", occurredAt: Date().addingTimeInterval(-10))], enqueue: false)
        var article = fixture.article; article.url = secondURL
        try fixture.cache().save(.init(accountID: "local", url: secondURL, snapshot: article))
        let provider = ControlledSummaryProvider()
        let service = service(fixture, provider: provider)
        _ = await service.handle(.init(command: "snapshot"))
        _ = await provider.nextRequest()
        let error = Data(#"{"error":{"code":"model_not_found","param":"model"}}"#.utf8)
        await provider.complete(OpenAISummaryProvider.decode(error, model: "gpt-5.6-luna", status: 404))
        try await waitUntil { try fixture.ledger().state().failure != nil }
        let paused = await service.handle(.init(command: "snapshot"))
        #expect(paused.summaryUsage?.status.contains("model is unavailable") == true)
        #expect(await provider.count == 1)
        #expect(try fixture.ledger().usage().reserved == old.reservation)
        #expect(try fixture.ledger().usage().current.failures == 2)
        #expect(paused.items.allSatisfy { $0.state == .unread && $0.summaryTitle == nil })
        // Reopening the ledger keeps the circuit open; no global error becomes
        // a source-unavailable event or a loop across the remaining library.
        #expect(try fixture.ledger().state().failure?.kind == .model)
        _ = await service.handle(.init(command: "retrySummaries", expectedAccountID: "local"))
        let retry = await provider.nextRequest()
        await provider.complete(reply(title: title, id: retry.id))
        let remaining = await provider.nextRequest()
        await provider.complete(reply(title: title, id: remaining.id))
        try await waitUntil { try fixture.ledger().usage().current.successes == 2 }
        #expect(try fixture.ledger().usage().current.failures == 2)
        #expect(try fixture.ledger().usage().reserved == old.reservation)
        #expect(try fixture.ledger().state().attempts.count == 4)
    }

    @Test func backfillHistoryAndManualEditRacePreserveReadingAndPrivateNotes() async throws {
        let fixture = try SummaryFixture(); defer { fixture.remove() }
        _ = try fixture.store.decide(url: fixture.url, occurrenceID: "first", state: .dismissed)
        try fixture.store.saveNotes("Private note excluded from requests", for: fixture.url, replacing: "")
        try saved(fixture)
        let provider = ControlledSummaryProvider()
        let service = service(fixture, provider: provider)
        let pending = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(pending.items.first?.displayTitle == "Publisher title")
        let request = await provider.nextRequest()
        #expect(!String(decoding: request.body, as: UTF8.self).contains("Private note"))
        let edited = await service.handle(ServiceRequest(command: "editTitle", requestID: "edit", expectedAccountID: "local", url: fixture.url, text: "Owner wording wins"))
        #expect(edited.error == nil)
        await provider.complete(reply(title: title, id: request.id))
        try await waitUntil { try fixture.ledger().state().attempts.first?.outcome != .reserved }
        let done = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(done.items.first?.displayTitle == "Owner wording wins")
        #expect(done.items.first?.state == .dismissed)
        #expect(try fixture.ledger().state().attempts.first?.outcome == .discarded)
        #expect(await provider.count == 1)
    }

    @Test func repairUsesSameModelAndEveryAttemptCounts() async throws {
        let fixture = try SummaryFixture(); defer { fixture.remove() }; try saved(fixture)
        let provider = ControlledSummaryProvider(), service = service(fixture, provider: provider)
        _ = await service.handle(ServiceRequest(command: "snapshot"))
        let first = await provider.nextRequest()
        var settings = SummarySettings(); settings.model = "gpt-5.6-sol"
        _ = await service.handle(ServiceRequest(command: "summarySettings", expectedAccountID: "local", summarySettings: settings))
        var malformed = reply(title: nil, id: first.id); malformed.valid = false; malformed.repairable = true
        await provider.complete(malformed)
        let second = await provider.nextRequest()
        #expect(second.model == "gpt-5.6-luna")
        #expect(second.id != first.id)
        await provider.complete(reply(title: title, id: second.id))
        try await waitUntil { try fixture.store.snapshot().events.contains { $0.summary?.kind == .generated } }
        #expect(try fixture.ledger().state().attempts.count == 2)
        #expect(try fixture.ledger().usage().current.failures == 1)
        #expect(try fixture.ledger().state().attempts.allSatisfy { $0.rate.model == "gpt-5.6-luna" })
        #expect(try fixture.ledger().state().settings.model == "gpt-5.6-sol")
        // Refreshes and resends retain the generated title without another request.
        var refreshed = fixture.article; refreshed.fetchedAt = Date().addingTimeInterval(60)
        try fixture.cache().save(ContentReply(accountID: "local", url: fixture.url, snapshot: refreshed))
        try fixture.store.merge([ReadingEvent(id: "resent", url: fixture.url, kind: .occurrence, occurrenceID: "resent", occurredAt: Date().addingTimeInterval(60))], enqueue: true)
        _ = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(await provider.count == 2)
    }

    @Test func repairBudgetAndUnknownChargeKeepExistingTitle() async throws {
        let fixture = try SummaryFixture(); defer { fixture.remove() }; try saved(fixture)
        _ = try fixture.store.setSummary(url: fixture.url, value: .init(kind: .edited, text: "My stable title"))
        let provider = ControlledSummaryProvider(), service = service(fixture, provider: provider)
        _ = await service.handle(ServiceRequest(command: "regenerateTitle", requestID: "regen", expectedAccountID: "local", url: fixture.url))
        let first = await provider.nextRequest()
        var settings = SummarySettings(); settings.budgetNanodollars = 0
        _ = await service.handle(ServiceRequest(command: "summarySettings", expectedAccountID: "local", summarySettings: settings))
        var malformed = SummaryProviderReply(); malformed.repairable = true
        await provider.complete(malformed)
        try await waitUntil { try fixture.store.snapshot().events.contains { $0.summary?.kind == .unavailable } }
        let done = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(done.items.first?.displayTitle == "My stable title")
        #expect(done.items.first?.state == .unread)
        #expect(done.summaryUsage?.current.unresolved == 1)
        #expect((done.summaryUsage?.reserved ?? 0) > 0)
        #expect(await provider.count == 1)
        #expect(try fixture.ledger().state().attempts.first?.id == first.id)
    }

    @Test func changedRevisionRejectsOldOutputAndUsesNewSavedText() async throws {
        let fixture = try SummaryFixture(); defer { fixture.remove() }; try saved(fixture)
        let provider = ControlledSummaryProvider(), service = service(fixture, provider: provider)
        _ = await service.handle(ServiceRequest(command: "snapshot"))
        let first = await provider.nextRequest()
        var updated = fixture.article
        updated.body = "<p>New public text says the initial finding was withdrawn after errors in the experiment.</p>"
        try fixture.cache().save(ContentReply(accountID: "local", url: fixture.url, snapshot: updated))
        await provider.complete(reply(title: title, id: first.id))
        let second = await provider.nextRequest()
        #expect(String(decoding: second.body, as: UTF8.self).contains("withdrawn"))
        #expect(try fixture.store.snapshot().events.allSatisfy { $0.summary?.text != title })
        await provider.complete(reply(title: "Researchers withdraw preliminary battery findings after discovering errors in experiments", id: second.id))
        try await waitUntil { try fixture.store.snapshot().events.contains { $0.summary?.kind == .generated } }
    }

    @Test func accountSwitchDiscardsCallbackAndDoesNotUploadIt() async throws {
        let fixture = try SummaryFixture(); defer { fixture.remove() }
        let cloud = SummaryTestCloud()
        let selector = AccountStoreSelector(directory: fixture.root.appendingPathComponent("accounts"))
        let firstStore = try #require(try await selector.select(using: cloud).store)
        try firstStore.merge([ReadingEvent(id: "first", url: fixture.url, kind: .occurrence, occurrenceID: "first", occurredAt: Date())], enqueue: true)
        let cache = try ContentCache(url: firstStore.url.appendingPathExtension("content.sqlite3"), accountID: "one")
        try cache.save(ContentReply(accountID: "one", url: fixture.url, snapshot: fixture.article))
        let provider = ControlledSummaryProvider()
        let service = ReadingService(options: .init(arguments: ["--root", fixture.root.path]), enrichMetadata: false,
            syncTransport: cloud, summaryProvider: provider, summaryCredential: FixtureCredential(), networkIsUnmetered: { false })
        _ = await service.handle(ServiceRequest(command: "snapshot"))
        let request = await provider.nextRequest()
        await cloud.switchAccount("two")
        await provider.complete(reply(title: title, id: request.id))
        try await waitUntil { try fixture.ledger().state().attempts.first?.outcome != .reserved }
        let current = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(current.accountID == "two" && current.items.isEmpty)
        #expect(try firstStore.snapshot().events.allSatisfy { $0.kind != .summaryTitle })
        #expect(await cloud.uploaded.allSatisfy { $0.kind != .summaryTitle })
        #expect(try fixture.ledger().state().attempts.first?.outcome == .discarded)
    }

    @Test func restartRetainsReservationWithoutResubmissionAndRemovedContentStaysRemoved() async throws {
        let fixture = try SummaryFixture(); defer { fixture.remove() }; try saved(fixture)
        let ledger = try fixture.ledger()
        _ = try ledger.reserve(id: "interrupted", rate: SummaryRate.supported[0], inputBound: 1000, outputBound: 160)
        let revision = OpaqueIdentity.hash(fixture.article.body + "\u{0}" + (fixture.article.title ?? "") + "\u{0}" + (fixture.article.byline ?? ""))
        try fixture.store.transaction { $0.local["summary-attempt:" + OpaqueIdentity.hash(fixture.url + "\u{0}initial\u{0}" + revision)] = "interrupted" }
        let provider = ControlledSummaryProvider(), service = service(fixture, provider: provider)
        let reply = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(reply.items.first?.summaryUnavailable == true)
        #expect(reply.summaryUsage?.current.unresolved == 1)
        #expect(await provider.count == 0)
        try fixture.cache().save(ContentReply(accountID: "local", url: fixture.url, fetch: .init(url: fixture.url, status: .removed)))
        _ = await service.handle(ServiceRequest(command: "regenerateTitle", expectedAccountID: "local", url: fixture.url))
        #expect(await provider.count == 0)
        #expect(try fixture.cache().read(url: fixture.url).fetch?.status == .removed)
    }

    @Test func budgetIncreaseStartsQueuedWorkAndTwoBadFormatsStop() async throws {
        let fixture = try SummaryFixture(); defer { fixture.remove() }; try saved(fixture)
        var settings = SummarySettings(); settings.budgetNanodollars = 0
        try fixture.ledger().configure(settings)
        let provider = ControlledSummaryProvider(), service = service(fixture, provider: provider)
        let paused = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(paused.items.first?.summaryUnavailable != true)
        #expect(await provider.count == 0)
        settings.budgetNanodollars = 1_000_000_000
        _ = await service.handle(ServiceRequest(command: "summarySettings", summarySettings: settings))
        for _ in 0..<2 {
            let request = await provider.nextRequest()
            var malformed = reply(title: nil, id: request.id); malformed.valid = false; malformed.repairable = true
            await provider.complete(malformed)
        }
        try await waitUntil { try fixture.store.snapshot().events.contains { $0.summary?.kind == .unavailable } }
        _ = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(await provider.count == 2)
        #expect(try fixture.ledger().usage().current.failures == 2)
        #expect(try LibraryProjection.items(events: fixture.store.snapshot().events).first?.displayTitle == "Publisher title")
    }

    @Test func newReadableRevisionRecoversUnavailableWithoutRetryingUnchangedFailures() async throws {
        let fixture = try SummaryFixture(); defer { fixture.remove() }
        try fixture.cache().save(ContentReply(accountID: "local", url: fixture.url, fetch: .init(url: fixture.url, status: .unavailable)))
        let provider = ControlledSummaryProvider(), service = service(fixture, provider: provider)
        let unavailable = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(unavailable.items.first?.summaryUnavailable == true)
        try saved(fixture)
        _ = await service.handle(ServiceRequest(command: "snapshot"))
        let first = await provider.nextRequest()
        await provider.complete(reply(title: nil, id: first.id))
        try await waitUntil { try fixture.ledger().state().attempts.first?.outcome == .failed }
        _ = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(await provider.count == 1)
        var revised = fixture.article; revised.body += "<p>The authors later published detailed supporting results and the full methods.</p>"
        try fixture.cache().save(ContentReply(accountID: "local", url: fixture.url, snapshot: revised))
        _ = await service.handle(ServiceRequest(command: "snapshot"))
        let second = await provider.nextRequest()
        await provider.complete(reply(title: title, id: second.id))
        try await waitUntil { try fixture.store.snapshot().events.contains { $0.summary?.kind == .generated } }
        #expect(try LibraryProjection.items(events: fixture.store.snapshot().events).first?.summaryTitle == title)
    }

    @Test func machineSettingsRemainAvailableWithoutAnICloudAccount() async throws {
        let fixture = try SummaryFixture(); defer { fixture.remove() }
        let cloud = SummaryTestCloud(); await cloud.switchAccount("")
        let service = ReadingService(options: .init(arguments: ["--root", fixture.root.path]), enrichMetadata: false,
            syncTransport: cloud, summaryProvider: ControlledSummaryProvider(), summaryCredential: FixtureCredential())
        let snapshot = await service.handle(ServiceRequest(command: "snapshot"))
        #expect(!snapshot.canMutate && snapshot.summaryUsage != nil)
        var settings = SummarySettings(); settings.enabled = false; settings.model = "gpt-5.6-terra"
        let changed = await service.handle(ServiceRequest(command: "summarySettings", summarySettings: settings))
        #expect(changed.error == nil && changed.summaryUsage?.settings == settings)
        let edit = await service.handle(ServiceRequest(command: "editTitle", expectedAccountID: "local", url: fixture.url, text: "Wrong account"))
        #expect(try fixture.store.snapshot().events.allSatisfy { $0.kind != .summaryTitle })
        #expect(!edit.canMutate)
    }

    private func saved(_ fixture: SummaryFixture) throws {
        try fixture.cache().save(ContentReply(accountID: "local", url: fixture.url, snapshot: fixture.article))
    }
    private func service(_ fixture: SummaryFixture, provider: ControlledSummaryProvider) -> ReadingService {
        ReadingService(options: .init(arguments: ["--root", fixture.root.path]), enrichMetadata: false,
                       summaryProvider: provider, summaryCredential: FixtureCredential(), networkIsUnmetered: { false })
    }
    private func reply(title: String?, id: String) -> SummaryProviderReply {
        SummaryProviderReply(title: title, valid: true, tokens: .init(input: 100, cached: 0, cacheWrite: 20, output: 20), responseID: id, priced: true)
    }
}
extension SummaryFixture {
    func cache() throws -> ContentCache { try ContentCache(url: store.url.appendingPathExtension("content.sqlite3"), accountID: "local") }
    func ledger() throws -> SummaryLedger { try SummaryLedger(url: root.appendingPathComponent("summaries/usage.sqlite3")) }
}
private struct FixtureCredential: SummaryCredentialStoring {
    func read() throws -> String? { "synthetic-key-never-sent" }
    func save(_ key: String) throws {}
    func remove() throws {}
}
private actor ControlledSummaryProvider: SummaryProviding {
    struct Request: Sendable { var body: Data; var id: String; var model: String }
    var count = 0
    private var queued: [Request] = []
    private var requestWaiter: CheckedContinuation<Request, Never>?
    private var responseWaiter: CheckedContinuation<SummaryProviderReply, Never>?
    func generate(body: Data, key: String, requestID: String, model: String) async throws -> SummaryProviderReply {
        count += 1
        let request = Request(body: body, id: requestID, model: model)
        return await withCheckedContinuation { continuation in
            responseWaiter = continuation
            if let waiter = requestWaiter { requestWaiter = nil; waiter.resume(returning: request) }
            else { queued.append(request) }
        }
    }
    func nextRequest() async -> Request {
        if !queued.isEmpty { return queued.removeFirst() }
        return await withCheckedContinuation { requestWaiter = $0 }
    }
    func complete(_ reply: SummaryProviderReply) { responseWaiter?.resume(returning: reply); responseWaiter = nil }
}
private actor SummaryTestCloud: CloudTransport {
    var account = "one"
    var uploaded: [ReadingEvent] = []
    func switchAccount(_ value: String) { account = value }
    func accountState() async throws -> CloudAccountState { account.isEmpty ? .signedOut : .available(account) }
    func prepare(accountID: String) async throws { guard account == accountID else { throw CloudSyncError.accountChanged } }
    func upload(events: [ReadingEvent], accountID: String) async throws -> CloudUploadResult {
        guard account == accountID else { throw CloudSyncError.accountChanged }
        uploaded += events; return .init(acknowledged: Set(events.map(\.id)))
    }
    func fetchChanges(token: Data?, accountID: String) async throws -> CloudPage { .init(events: [], token: Data()) }
}
private func waitUntil(_ predicate: () throws -> Bool) async throws {
    for _ in 0..<200 {
        if try predicate() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    try #require(try predicate(), "Summary service did not reach the expected committed state")
}
#endif

@Suite("Representative public source fixtures")
struct SummarySourceFixtures {
    @Test(arguments: [
        ("<p>The author argues that cities should invest in safer cycle lanes rather than expanding roads. This is their opinion.</p>", "The author argues safer cycle lanes deserve priority over road expansion", ContentKind.article, false),
        ("<p>Jordan alleges that the company concealed test failures. The company denies the allegations; no court finding is reported.</p>", "Jordan alleges concealed test failures while the company denies wrongdoing", ContentKind.tweet, false),
        ("<p>A preliminary study reports longer battery life under laboratory conditions. Commercial performance remains unknown.</p>", "A preliminary study reports longer battery life under laboratory conditions", ContentKind.article, true),
        ("<p>I think small teams should write fewer abstractions and improve clear interfaces first. This is my experience, not a universal rule.</p>", "The author favors clear interfaces over abstractions for small teams", ContentKind.tweet, false)
    ])
    func preservesSourceContextAndValidatesReferenceTitles(body: String, title: String, kind: ContentKind, partial: Bool) throws {
        var snapshot = ContentSnapshot(url: kind == .tweet ? "https://x.com/example/status/123" : "https://example.com/article",
            kind: kind, byline: "Public author", body: body, extractorVersion: "synthetic")
        snapshot.missingMedia = partial ? 1 : 0
        let source = try PublicSummarySource(snapshot: snapshot)
        #expect(source.partial == partial)
        #expect(source.author == "Public author")
        #expect(SummaryTitle.validGeneratedText(title))
        let reply = OpenAISummaryProvider.decode(try response(title: title), model: "gpt-5.6-luna")
        #expect(reply.valid && reply.title == title)
        // These are hand-reviewed reference outputs, not evidence of live model quality.
    }
}
