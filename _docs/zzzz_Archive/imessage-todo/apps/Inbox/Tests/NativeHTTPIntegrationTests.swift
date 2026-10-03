import Foundation
import Testing
@testable import InboxCore

/// Opt-in real HTTP tests. The runner owns a temporary SQLite server and device
/// folder. Only this test adapter supplies the synthetic proxy identity.
@Suite(.serialized, .timeLimit(.minutes(1)), .enabled(if: ProcessInfo.processInfo.environment["INBOX_FIXTURE_PORT"] != nil))
@MainActor struct NativeHTTPIntegrationTests {
    @Test func nativeClientReceiptsAndServerRestart() async throws {
        let environment = ProcessInfo.processInfo.environment
        let folder = URL(fileURLWithPath: try #require(environment["INBOX_FIXTURE_DEVICE"]))
        let file = folder.appendingPathComponent("device.json")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LoopbackInboxProtocol.self]
        let client = try InboxClient(origin: "https://inbox.fixture.test", configuration: configuration)
        let box = try Outbox(file: file)

        if environment["INBOX_FIXTURE_PHASE"] == "restart" {
            let items = try await client.items()
            let item = try #require(items.first)
            #expect(items.count == 1)
            #expect(item.title == "Native HTTP fixture")
            #expect(item.notes == "Foreground refresh from another client")
            #expect(item.state == "done")
            #expect(box.state.pending.count == 1)
            let action = try #require(box.state.pending.first)
            try box.confirm(action, item: await client.deliver(action))
            #expect(box.state.pending.isEmpty)
            #expect(try await client.items().count == 1)
            return
        }

        #expect(try await client.items().isEmpty)
        let capture = PendingAction(changes: ItemChanges(title: "Native HTTP fixture", workflow: "inbox"))
        try box.enqueue(capture)
        // Commit on the real server, then lose the HTTP acknowledgment.
        LoopbackInboxProtocol.dropNextMutationResponse()
        await #expect(throws: (any Error).self) { try await client.deliver(capture) }
        #expect(box.state.pending.map(\.id) == [capture.id])
        let restarted = try Outbox(file: file)
        let retained = try #require(restarted.state.pending.first)
        let item = try await client.deliver(retained)
        try restarted.confirm(retained, item: item)
        #expect(try await client.items().count == 1)
        #expect(restarted.state.pending.isEmpty)

        let edit = PendingAction(itemID: item.id, revision: item.revision, changes: ItemChanges(state: "done"))
        try restarted.enqueue(edit)
        let done = try await client.deliver(edit)
        try restarted.confirm(edit, item: done)
        let otherClient = try InboxClient(origin: "https://inbox.fixture.test", configuration: configuration)
        let secondEdit = PendingAction(itemID: done.id, revision: done.revision, changes: ItemChanges(notes: "Second client edit"))
        let newer = try await otherClient.deliver(secondEdit)
        let replay = try await client.deliver(edit)
        #expect(replay.revision == done.revision) // Frozen acknowledgment.
        #expect(try await client.items().first?.revision == newer.revision)

        // Exercise the delivered coordinator and foreground loop with real HTTP,
        // using a shorter pause solely to keep this isolated test fast.
        try restarted.update { $0.origin = "https://inbox.fixture.test" }
        let updates = AsyncStream<[InboxItem]>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let synchronizer = InboxSynchronizer(outbox: restarted, makeClient: { _ in client }, event: { event in
            if case .finished = event { updates.continuation.yield(restarted.state.items) }
        })
        let foreground = ForegroundRefresh(operation: { await synchronizer.synchronize() },
            pause: { try await Task.sleep(for: .milliseconds(25)) })
        let loop = Task { await foreground.run() }
        defer { loop.cancel(); updates.continuation.finish() }
        var snapshots = updates.stream.makeAsyncIterator()
        let initial = try #require(await snapshots.next())
        #expect(initial.first?.notes == "Second client edit")
        let external = PendingAction(itemID: newer.id, revision: newer.revision,
            changes: ItemChanges(notes: "Foreground refresh from another client"))
        let externalItem = try await otherClient.deliver(external)
        while let snapshot = await snapshots.next() {
            if snapshot.first?.revision == externalItem.revision {
                #expect(snapshot.first?.notes == externalItem.notes)
                break
            }
        }
        #expect(restarted.state.items.first?.revision == externalItem.revision)
        loop.cancel()
        await loop.value
        let conflict = PendingAction(itemID: done.id, revision: done.revision, changes: ItemChanges(title: "Stale edit"))
        await #expect(throws: DeliveryError.rejected(409)) { try await client.deliver(conflict) }
        // Leave a duplicate capture queued across both the server and device restart.
        let pending = try Outbox(file: folder.appendingPathComponent("pending.json"))
        try pending.enqueue(capture)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: folder.appendingPathComponent("pending.json"), to: file)
    }
}

/// Real URLSession transport to a loopback-only test host. No production HTTP/TLS
/// exception or proxy identity injection is added to InboxClient.
private final class LoopbackInboxProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var dropMutation = false
    private let taskLock = NSLock()
    private var relayTask: URLSessionDataTask?

    static func dropNextMutationResponse() { lock.withLock { dropMutation = true } }
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "inbox.fixture.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let original = request.url,
              let port = ProcessInfo.processInfo.environment["INBOX_FIXTURE_PORT"].flatMap(Int.init),
              (1...65535).contains(port),
              var parts = URLComponents(url: original, resolvingAgainstBaseURL: false) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return
        }
        parts.scheme = "http"; parts.host = "127.0.0.1"; parts.port = port
        var forwarded = request
        forwarded.url = parts.url
        forwarded.setValue("inbox.fixture.test", forHTTPHeaderField: "Host")
        forwarded.setValue("owner@fixture.test", forHTTPHeaderField: "Tailscale-User-Login")
        if forwarded.httpBody == nil, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var body = Data(), buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count < 0 { client?.urlProtocol(self, didFailWithError: stream.streamError ?? URLError(.cannotDecodeRawData)); return }
                if count == 0 { break }
                body.append(contentsOf: buffer.prefix(count))
            }
            forwarded.httpBody = body
        }
        let drop = Self.lock.withLock {
            if request.httpMethod == "POST", Self.dropMutation { Self.dropMutation = false; return true }
            return false
        }
        let task = URLSession.shared.dataTask(with: forwarded) { [self] data, response, error in
            if let error { client?.urlProtocol(self, didFailWithError: error); return }
            if drop { client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost)); return }
            guard let response = response as? HTTPURLResponse,
                  let wrapped = HTTPURLResponse(url: original, statusCode: response.statusCode, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse)); return
            }
            client?.urlProtocol(self, didReceive: wrapped, cacheStoragePolicy: .notAllowed)
            if let data { client?.urlProtocol(self, didLoad: data) }
            client?.urlProtocolDidFinishLoading(self)
        }
        taskLock.withLock { self.relayTask = task }
        task.resume()
    }
    override func stopLoading() { taskLock.withLock { relayTask?.cancel() } }
}
