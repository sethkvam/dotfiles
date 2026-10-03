import Foundation

public final class InboxClient: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    public let origin: URL
    private let configuration: URLSessionConfiguration
    public convenience init(origin: String) throws {
        try self.init(origin: origin, configuration: .ephemeral)
    }
    init(origin: String, configuration: URLSessionConfiguration) throws {
        guard let parts = URLComponents(string: origin), parts.scheme == "https", parts.host != nil,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty, parts.port.map({ (1...65535).contains($0) }) ?? true,
              let url = parts.url else { throw DeliveryError.invalidOrigin }
        self.origin = url
        self.configuration = configuration
    }
    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil) // Never forward inbox content to a redirect destination.
    }
    private func request(path: String, body: Data? = nil, csrf: String? = nil) async throws -> Data {
        let configuration = self.configuration.copy() as! URLSessionConfiguration
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: URL(string: path, relativeTo: origin)!.absoluteURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let body {
            request.httpMethod = "POST"; request.httpBody = body
            request.setValue(origin.absoluteString, forHTTPHeaderField: "Origin")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(csrf, forHTTPHeaderField: "X-CSRF-Token")
        }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw DeliveryError.invalidReceipt }
        guard response.statusCode == 200 else { throw DeliveryError.rejected(response.statusCode) }
        return data
    }
    public func deliver(_ action: PendingAction) async throws -> InboxItem {
        let config = try JSONDecoder().decode(ServerConfig.self, from: await request(path: "/api/config"))
        if action.itemID != nil && !(config.capabilities ?? []).contains("edit-receipts-v1") { throw DeliveryError.incompatibleServer }
        return try JSONDecoder().decode(InboxItem.self, from: await request(path: action.path, body: action.body(), csrf: config.csrf_token))
    }
    public func items() async throws -> [InboxItem] {
        try JSONDecoder().decode(ItemList.self, from: await request(path: "/api/items?state=all")).items
    }
}
