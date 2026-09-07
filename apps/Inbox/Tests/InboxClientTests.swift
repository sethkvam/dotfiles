import Foundation
import Testing
@testable import InboxCore

@Suite(.serialized) struct InboxClientTests {
    private func client() throws -> InboxClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureURLProtocol.self]
        return try InboxClient(origin: "https://inbox.example.ts.net", configuration: configuration)
    }
    @Test func usesAuthenticatedOriginAndFreshCSRFWithoutSpoofingIdentity() async throws {
        FixtureURLProtocol.reset()
        let action = PendingAction(changes: ItemChanges(title: "Fixture", workflow: "inbox"))
        let client = try client()
        let result = try await client.deliver(action)
        let requests = FixtureURLProtocol.requests()
        #expect(result.id == "00000000-0000-4000-8000-000000000001")
        #expect(requests.count == 2)
        #expect(requests[0].url?.path == "/api/config")
        #expect(requests[1].url?.path == "/api/items")
        #expect(requests[1].value(forHTTPHeaderField: "Origin") == "https://inbox.example.ts.net")
        #expect(requests[1].value(forHTTPHeaderField: "X-CSRF-Token") == "fixture-token-1")
        #expect(requests[1].value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "Tailscale-User-Login") == nil })
        _ = try await client.deliver(action)
        #expect(FixtureURLProtocol.requests()[3].value(forHTTPHeaderField: "X-CSRF-Token") == "fixture-token-2")
    }
    @Test func oldServerBlocksEditBeforeSendingMutation() async throws {
        FixtureURLProtocol.reset(capabilities: false)
        let action = PendingAction(itemID: "00000000-0000-4000-8000-000000000001", revision: 1, changes: ItemChanges(state: "done"))
        let client = try client()
        await #expect(throws: DeliveryError.incompatibleServer) { try await client.deliver(action) }
        #expect(FixtureURLProtocol.requests().count == 1)
    }
    @Test func accessDeniedNeverProducesReceipt() async throws {
        FixtureURLProtocol.reset(status: 403)
        let action = PendingAction(changes: ItemChanges(title: "Fixture", workflow: "inbox"))
        let client = try client()
        await #expect(throws: DeliveryError.rejected(403)) { try await client.deliver(action) }
        #expect(FixtureURLProtocol.requests().count == 1)
    }
}
