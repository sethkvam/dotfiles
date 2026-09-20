import Foundation

public enum ContentKind: String, Codable, Sendable { case article, tweet }
public enum ContentStatus: String, Codable, Sendable { case queued, loading, ready, stale, unavailable, failure, cancelled, removed }
public struct ContentSnapshot: Codable, Equatable, Sendable {
    public var url: String
    public var kind: ContentKind
    public var title: String?
    public var byline: String?
    public var publishedDate: String?
    public var body: String
    public var fetchedAt: Date
    public var extractorVersion: String
    public var missingMedia: Int?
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
    public var batchID: String?
    public var allowsCellular: Bool?
    public var explicit: Bool?
    public init(url: String, status: ContentStatus, attempts: Int = 0, retryAt: Date? = nil, message: String? = nil,
                batchID: String? = nil, allowsCellular: Bool = false, explicit: Bool = false) {
        self.url = url; self.status = status; self.attempts = attempts; self.retryAt = retryAt; self.message = message
        self.batchID = batchID; self.allowsCellular = allowsCellular; self.explicit = explicit
    }
}
public struct DownloadSummary: Codable, Equatable, Sendable {
    public var bytes: Int64 = 0
    public var saved: Int = 0
    public var queued: Int = 0
    public var failed: Int = 0
    public var batchTotal: Int = 0
    public var batchCompleted: Int = 0
    public var batchCancelled: Bool = false
    public var storagePaused: Bool = false
    public var unmetered: Bool = true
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
