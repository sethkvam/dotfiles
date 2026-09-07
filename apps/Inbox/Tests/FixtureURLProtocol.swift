import Foundation

/// Synthetic responses only. Serialized tests own this locked transport fixture.
final class FixtureURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var captured: [URLRequest] = []
    nonisolated(unsafe) private static var capabilities = true
    nonisolated(unsafe) private static var status = 200
    nonisolated(unsafe) private static var configCount = 0
    static func reset(capabilities: Bool = true, status: Int = 200) {
        lock.withLock { captured = []; self.capabilities = capabilities; self.status = status; configCount = 0 }
    }
    static func requests() -> [URLRequest] { lock.withLock { captured } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let (status, body): (Int, String) = Self.lock.withLock {
            Self.captured.append(request)
            if request.url?.path == "/api/config" {
                Self.configCount += 1
                return (Self.status, "{\"csrf_token\":\"fixture-token-\(Self.configCount)\",\"capabilities\":\(Self.capabilities ? "[\"edit-receipts-v1\"]" : "[]")}")
            }
            return (Self.status, "{\"id\":\"00000000-0000-4000-8000-000000000001\",\"title\":\"Fixture\",\"notes\":\"\",\"workflow\":\"inbox\",\"labels\":[],\"urls\":[],\"state\":\"active\",\"revision\":1,\"updated_at\":\"2026-09-07\"}")
        }
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
