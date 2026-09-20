import Foundation
import Darwin
import ImageIO

public protocol ContentFetching: Sendable {
    func fetch(url: String) async throws -> ContentSnapshot
    func fetch(url: String, allowExpensive: Bool) async throws -> ContentSnapshot
}
public extension ContentFetching {
    func fetch(url: String, allowExpensive: Bool) async throws -> ContentSnapshot { try await fetch(url: url) }
}

public enum ContentError: Error, LocalizedError, Sendable, Equatable {
    case unsafeURL, unavailable, tooLarge, timeout, network, extraction
    public var isUnavailable: Bool { self == .unavailable || self == .unsafeURL }
    public var errorDescription: String? {
        switch self {
        case .unsafeURL: return "This address cannot be loaded in the reader."
        case .unavailable: return "Reader content is unavailable. Open the original page to continue."
        case .tooLarge: return "This page is too large for the reader."
        case .timeout: return "The page took too long to load. Try again later."
        case .network: return "The page could not be downloaded. Check your connection and try again."
        case .extraction: return "The page could not be prepared for reading. Open the original page to continue."
        }
    }
}

public struct DefaultContentFetcher: ContentFetching {
    static let maximumBytes = 3 * 1024 * 1024
    static let maximumRedirects = 5
    let client: any ArticleHTTPClient
    let validateHost: @Sendable (URL) async throws -> Void
    let extract: @Sendable (String, URL, String) async throws -> ContentSnapshot
    public init() {
        client = BoundedArticleHTTPClient()
        validateHost = { try await PublicArticleURL.resolve($0) }
        extract = { try await HTMLArticleExtractor().extract(html: $0, sourceURL: $1, identity: $2) }
    }
    init(client: any ArticleHTTPClient, validateHost: @escaping @Sendable (URL) async throws -> Void = { _ in },
         extract: @escaping @Sendable (String, URL, String) async throws -> ContentSnapshot) {
        self.client = client; self.validateHost = validateHost; self.extract = extract
    }
    public func fetch(url identity: String) async throws -> ContentSnapshot { try await fetch(url: identity, allowExpensive: true) }
    public func fetch(url identity: String, allowExpensive: Bool) async throws -> ContentSnapshot {
        var url = try PublicArticleURL.validate(identity)
        let requestedXPost = Self.isTweetURL(url)
        // X follows the same bounded public-page extraction path. A reference alone
        // is never recorded as a saved copy.
        let deadline = Date().addingTimeInterval(25)
        do {
            for redirects in 0...Self.maximumRedirects {
                try Task.checkCancellation()
                try await validateHost(url)
                let remaining = deadline.timeIntervalSinceNow
                guard remaining > 0 else { throw ContentError.timeout }
                let response = try await client.get(url: url, maximumBytes: Self.maximumBytes, timeout: remaining, allowExpensive: allowExpensive)
                if [301, 302, 303, 307, 308].contains(response.status) {
                    guard redirects < Self.maximumRedirects,
                          let location = response.location,
                          let next = URL(string: location, relativeTo: url)?.absoluteURL else { throw ContentError.unavailable }
                    url = try PublicArticleURL.validate(next.absoluteString)
                    continue
                }
                guard (200...299).contains(response.status),
                      ["text/html", "application/xhtml+xml"].contains(response.mimeType.lowercased()) else { throw ContentError.unavailable }
                if requestedXPost && !Self.isTweetURL(url) { throw ContentError.unavailable }
                guard response.data.count <= Self.maximumBytes else { throw ContentError.tooLarge }
                // A few otherwise UTF-8 sites contain malformed bytes. Lossy UTF-8
                // preserves readable content without failing the entire article.
                let html: String
                if ["iso-8859-1", "windows-1252"].contains(response.encoding?.lowercased() ?? "") {
                    html = String(data: response.data, encoding: .windowsCP1252) ?? String(decoding: response.data, as: UTF8.self)
                } else { html = String(decoding: response.data, as: UTF8.self) }
                let snapshot = try await extract(html, url, identity)
                var saved = try await inlineImages(snapshot, deadline: deadline, allowExpensive: allowExpensive)
                if requestedXPost { saved.kind = .tweet }
                return saved
            }
            throw ContentError.unavailable
        } catch is CancellationError { throw CancellationError() }
        catch let error as ContentError { throw error }
        catch let error as URLError where error.code == .timedOut { throw ContentError.timeout }
        catch { throw ContentError.network }
    }
    /// Only this bounded native fetch path may introduce data images. The DOM
    /// sanitizer already removed all source-provided data URIs and active markup.
    private func inlineImages(_ snapshot: ContentSnapshot, deadline: Date, allowExpensive: Bool) async throws -> ContentSnapshot {
        var snapshot = snapshot
        let tags = try NSRegularExpression(pattern: #"<img\b[^>]*>"#)
        let sources = try NSRegularExpression(pattern: #"\ssrc="([^"]*)""#)
        let body = snapshot.body as NSString
        let matches = tags.matches(in: snapshot.body, range: NSRange(location: 0, length: body.length))
        var replacements: [(NSRange, String)] = []
        var known: [String: String] = [:]
        var attempted = 0
        for match in matches {
            try Task.checkCancellation()
            let tag = body.substring(with: match.range)
            guard let source = sources.firstMatch(in: tag, range: NSRange(location: 0, length: (tag as NSString).length)) else { continue }
            let escaped = (tag as NSString).substring(with: source.range(at: 1))
            let address = escaped.replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&amp;", with: "&")
            let replacement: String
            if attempted >= 3 || deadline.timeIntervalSinceNow <= 0 { replacement = "" }
            else if let cached = known[address] { attempted += 1; replacement = cached }
            else {
                attempted += 1
                do {
                    let image = try await downloadImage(address, deadline: deadline, allowExpensive: allowExpensive)
                    replacement = " src=\"data:" + image.mimeType.lowercased() + ";base64," + image.data.base64EncodedString() + "\""
                } catch is CancellationError { throw CancellationError() }
                catch { replacement = "" }
                known[address] = replacement
            }
            replacements.append((NSRange(location: match.range.location + source.range.location, length: source.range.length), replacement))
        }
        let output = NSMutableString(string: snapshot.body)
        for (range, replacement) in replacements.reversed() { output.replaceCharacters(in: range, with: replacement) }
        snapshot.body = output as String
        snapshot.missingMedia = replacements.filter { $0.1.isEmpty }.count
        return snapshot
    }
    private func downloadImage(_ address: String, deadline: Date, allowExpensive: Bool) async throws -> ArticleHTTPResponse {
        var url = try PublicArticleURL.validate(address)
        for redirects in 0...Self.maximumRedirects {
            try Task.checkCancellation()
            guard deadline.timeIntervalSinceNow > 0 else { throw ContentError.timeout }
            try await validateHost(url)
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { throw ContentError.timeout }
            let response = try await client.get(url: url, maximumBytes: 80 * 1024, timeout: min(5, remaining), allowExpensive: allowExpensive)
            if [301, 302, 303, 307, 308].contains(response.status) {
                guard redirects < Self.maximumRedirects, let location = response.location,
                      let next = URL(string: location, relativeTo: url)?.absoluteURL else { throw ContentError.unavailable }
                url = try PublicArticleURL.validate(next.absoluteString); continue
            }
            guard (200...299).contains(response.status), response.data.count <= 80 * 1024,
                  Self.isSafeRaster(response.data, mimeType: response.mimeType) else { throw ContentError.unavailable }
            return response
        }
        throw ContentError.unavailable
    }
    static func isSafeRaster(_ data: Data, mimeType: String) -> Bool {
        let bytes = [UInt8](data.prefix(12))
        let signature: Bool
        switch mimeType.lowercased() {
        case "image/png": signature = bytes.starts(with: [137,80,78,71,13,10,26,10])
        case "image/jpeg": signature = bytes.starts(with: [255,216,255])
        case "image/gif": signature = bytes.starts(with: Array("GIF87a".utf8)) || bytes.starts(with: Array("GIF89a".utf8))
        case "image/webp": signature = bytes.count == 12 && bytes[0..<4].elementsEqual("RIFF".utf8) && bytes[8..<12].elementsEqual("WEBP".utf8)
        default: return false
        }
        guard signature, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        let frames = CGImageSourceGetCount(source)
        guard (1...100).contains(frames) else { return false }
        var pixels = 0
        for index in 0..<frames {
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  (1...4096).contains(width), (1...4096).contains(height) else { return false }
            pixels += width * height
            guard pixels <= 8_000_000 else { return false }
        }
        return true
    }
    static func isTweetURL(_ url: URL) -> Bool {
        guard ["x.com", "www.x.com", "twitter.com", "www.twitter.com"].contains(url.host?.lowercased() ?? "") else { return false }
        return url.path.range(of: #"^/[A-Za-z0-9_]{1,15}/status/[0-9]+/?$"#, options: .regularExpression) != nil
    }
}

struct ArticleHTTPResponse: Sendable {
    var status: Int
    var mimeType: String
    var encoding: String? = nil
    var location: String? = nil
    var data: Data
}
protocol ArticleHTTPClient: Sendable {
    func get(url: URL, maximumBytes: Int, timeout: TimeInterval) async throws -> ArticleHTTPResponse
    func get(url: URL, maximumBytes: Int, timeout: TimeInterval, allowExpensive: Bool) async throws -> ArticleHTTPResponse
}
extension ArticleHTTPClient {
    func get(url: URL, maximumBytes: Int, timeout: TimeInterval, allowExpensive: Bool) async throws -> ArticleHTTPResponse {
        try await get(url: url, maximumBytes: maximumBytes, timeout: timeout)
    }
}
struct BoundedArticleHTTPClient: ArticleHTTPClient {
    func get(url: URL, maximumBytes: Int, timeout: TimeInterval) async throws -> ArticleHTTPResponse {
        try await get(url: url, maximumBytes: maximumBytes, timeout: timeout, allowExpensive: true)
    }
    func get(url: URL, maximumBytes: Int, timeout: TimeInterval, allowExpensive: Bool) async throws -> ArticleHTTPResponse {
        let operation = ArticleDownload(maximumBytes: maximumBytes)
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { operation.start(url: url, timeout: timeout, allowExpensive: allowExpensive, continuation: $0) }
        } onCancel: { operation.finish(.failure(CancellationError())) }
    }
}

/// Delegate callbacks and cancellation share one lock. Every terminal path resumes
/// once and invalidates its ephemeral session; no cookies, credentials or cache.
private final class ArticleDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let maximumBytes: Int
    let lock = NSLock()
    var continuation: CheckedContinuation<ArticleHTTPResponse, Error>?
    var session: URLSession?
    var response: HTTPURLResponse?
    var data = Data()
    var completed = false
    init(maximumBytes: Int) { self.maximumBytes = maximumBytes }
    func start(url: URL, timeout: TimeInterval, allowExpensive: Bool, continuation: CheckedContinuation<ArticleHTTPResponse, Error>) {
        lock.lock()
        guard !completed else { lock.unlock(); continuation.resume(throwing: CancellationError()); return }
        self.continuation = continuation
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil; configuration.urlCredentialStorage = nil; configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.allowsExpensiveNetworkAccess = allowExpensive
        configuration.allowsConstrainedNetworkAccess = allowExpensive
        configuration.timeoutIntervalForRequest = min(15, timeout); configuration.timeoutIntervalForResource = timeout
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        self.session = session
        var request = URLRequest(url: url)
        request.setValue("text/html,application/xhtml+xml,image/png,image/jpeg,image/gif,image/webp", forHTTPHeaderField: "Accept")
        request.setValue("LaterReader/1.0", forHTTPHeaderField: "User-Agent")
        let task = session.dataTask(with: request)
        lock.unlock(); task.resume()
    }
    func finish(_ result: Result<ArticleHTTPResponse, Error>) {
        lock.lock()
        guard !completed else { lock.unlock(); return }; completed = true
        let continuation = continuation; self.continuation = nil
        let session = session; self.session = nil
        lock.unlock()
        session?.invalidateAndCancel(); continuation?.resume(with: result)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil) // Validate every redirect destination before a new request.
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust { completionHandler(.performDefaultHandling, nil) }
        else { completionHandler(.cancelAuthenticationChallenge, nil) }
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else { completionHandler(.cancel); finish(.failure(ContentError.unavailable)); return }
        guard response.expectedContentLength <= maximumBytes else { completionHandler(.cancel); finish(.failure(ContentError.tooLarge)); return }
        lock.lock(); self.response = http; lock.unlock()
        completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        lock.lock()
        let oversized = chunk.count > maximumBytes - data.count
        if !completed && !oversized { data.append(chunk) }
        lock.unlock()
        if oversized { finish(.failure(ContentError.tooLarge)) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)); return }
        lock.lock()
        let response = response; let data = data
        lock.unlock()
        guard let response else { finish(.failure(ContentError.network)); return }
        finish(.success(ArticleHTTPResponse(status: response.statusCode, mimeType: response.mimeType ?? "", encoding: response.textEncodingName,
            location: response.value(forHTTPHeaderField: "Location"), data: data)))
    }
}

/// DNS preflight rejects private/reserved answers as well as private literals. It
/// is defense in depth, not DNS pinning: URLSession resolves again at connection time.
enum PublicArticleURL {
    static func validate(_ text: String) throws -> URL {
        guard text.utf8.count <= 8192, let url = URL(string: text),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.user == nil, url.password == nil,
              let rawHost = url.host, !rawHost.isEmpty, url.port == nil || url.port == 80 || url.port == 443 else { throw ContentError.unsafeURL }
        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        let normalized = host.hasSuffix(".") ? String(host.dropLast()) : host
        guard normalized.contains("."), !["localhost", "local", "internal", "home", "test", "invalid"].contains(where: { normalized == $0 || normalized.hasSuffix("." + $0) }) else { throw ContentError.unsafeURL }
        if let address = IPv4Address(normalized), !isPublicIPv4(address) { throw ContentError.unsafeURL }
        // Conservatively refuse IPv6 literals; DNS IPv6 answers are checked below.
        guard !normalized.contains(":") else { throw ContentError.unsafeURL }
        return url
    }
    static func IPv4Address(_ host: String) -> UInt32? {
        var address = in_addr()
        guard inet_aton(host, &address) == 1 else { return nil }
        return UInt32(bigEndian: address.s_addr)
    }
    static func isPublicIPv4(_ address: UInt32) -> Bool {
        let a = address >> 24, b = (address >> 16) & 255, c = (address >> 8) & 255
        return !(a == 0 || a == 10 || a == 127 || a >= 224 ||
            (a == 100 && (64...127).contains(b)) || (a == 169 && b == 254) ||
            (a == 172 && (16...31).contains(b)) || (a == 192 && (b == 168 || b == 0)) ||
            (a == 198 && (b == 18 || b == 19 || (b == 51 && c == 100))) || (a == 203 && b == 0 && c == 113))
    }
    static func resolve(_ url: URL) async throws {
        guard let host = url.host else { throw ContentError.unsafeURL }
        let resolution = DNSResolution()
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { resolution.start(host: host, continuation: $0) }
        } onCancel: { resolution.finish(.failure(CancellationError())) }
    }
    static func isPublic(_ address: UnsafePointer<sockaddr>) -> Bool {
        if Int32(address.pointee.sa_family) == AF_INET {
            let value = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in.self).pointee
            return isPublicIPv4(UInt32(bigEndian: value.sin_addr.s_addr))
        }
        if Int32(address.pointee.sa_family) == AF_INET6 {
            var value = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in6.self).pointee.sin6_addr
            return withUnsafeBytes(of: &value) { bytes in
                // Global unicast only, excluding documentation and transition ranges.
                bytes[0] & 0xe0 == 0x20 && !(bytes[0] == 0x20 && bytes[1] == 0x01 && (bytes[2] == 0 || (bytes[2] == 0x0d && bytes[3] == 0xb8))) && !(bytes[0] == 0x20 && bytes[1] == 0x02)
            }
        }
        return false
    }
}
private final class DNSResolution: @unchecked Sendable {
    let lock = NSLock()
    var continuation: CheckedContinuation<Void, Error>?
    var completed = false
    func start(host: String, continuation: CheckedContinuation<Void, Error>) {
        lock.lock()
        guard !completed else { lock.unlock(); continuation.resume(throwing: CancellationError()); return }
        self.continuation = continuation; lock.unlock()
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { self.finish(.failure(ContentError.timeout)) }
        DispatchQueue.global(qos: .utility).async {
            var hints = addrinfo(); hints.ai_socktype = SOCK_STREAM; hints.ai_family = AF_UNSPEC
            var result: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else { self.finish(.failure(ContentError.network)); return }
            defer { freeaddrinfo(first) }
            var cursor: UnsafeMutablePointer<addrinfo>? = first
            while let current = cursor {
                guard let address = current.pointee.ai_addr, PublicArticleURL.isPublic(address) else { self.finish(.failure(ContentError.unsafeURL)); return }
                cursor = current.pointee.ai_next
            }
            self.finish(.success(()))
        }
    }
    func finish(_ result: Result<Void, Error>) {
        lock.lock()
        guard !completed else { lock.unlock(); return }; completed = true
        let continuation = continuation; self.continuation = nil; lock.unlock()
        continuation?.resume(with: result)
    }
}
