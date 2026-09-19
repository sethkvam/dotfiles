import Foundation

public enum ContentKind: String, Codable, Sendable { case article, tweet }
public enum ContentStatus: String, Codable, Sendable { case loading, ready, stale, unavailable, failure }
public struct ContentSnapshot: Codable, Equatable, Sendable {
    public var url: String
    public var kind: ContentKind
    public var title: String?
    public var byline: String?
    public var publishedDate: String?
    public var body: String
    public var fetchedAt: Date
    public var extractorVersion: String
    public init(url: String, kind: ContentKind = .article, title: String? = nil, byline: String? = nil,
                publishedDate: String? = nil, body: String, fetchedAt: Date = Date(), extractorVersion: String) {
        self.url = url; self.kind = kind; self.title = title; self.byline = byline
        self.publishedDate = publishedDate; self.body = body; self.fetchedAt = fetchedAt; self.extractorVersion = extractorVersion
    }
}
public struct ContentFetch: Codable, Equatable, Sendable {
    public var url: String
    public var status: ContentStatus
    public var attempts: Int
    public var retryAt: Date?
    public var message: String?
    public init(url: String, status: ContentStatus, attempts: Int = 0, retryAt: Date? = nil, message: String? = nil) {
        self.url = url; self.status = status; self.attempts = attempts; self.retryAt = retryAt; self.message = message
    }
}
public struct ContentReply: Codable, Equatable, Sendable {
    public var accountID: String
    public var url: String
    public var snapshot: ContentSnapshot?
    public var fetch: ContentFetch?
    public init(accountID: String, url: String, snapshot: ContentSnapshot? = nil, fetch: ContentFetch? = nil) {
        self.accountID = accountID; self.url = url; self.snapshot = snapshot; self.fetch = fetch
    }
}
