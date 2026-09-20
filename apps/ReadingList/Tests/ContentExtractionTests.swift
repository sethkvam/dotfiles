import Foundation
import Testing
@testable import ReadingCore
#if os(macOS)
import AppKit
#endif

private actor ScriptedArticleClient: ArticleHTTPClient {
    var responses: [ArticleHTTPResponse]
    var requests: [URL] = []
    init(_ responses: [ArticleHTTPResponse]) { self.responses = responses }
    func get(url: URL, maximumBytes: Int, timeout: TimeInterval) async throws -> ArticleHTTPResponse {
        requests.append(url)
        guard !responses.isEmpty else { throw URLError(.timedOut) }
        return responses.removeFirst()
    }
}
private let stubExtraction: @Sendable (String, URL, String) async throws -> ContentSnapshot = { html, source, identity in
    ContentSnapshot(url: identity, title: source.absoluteString, body: html, extractorVersion: "test")
}

struct ContentExtractionTests {
    @Test(arguments: ["file:///etc/passwd", "ftp://example.com/file", "http://localhost/", "http://127.0.0.1/", "http://10.0.0.1/", "https://192.168.1.2/", "http://169.254.169.254/", "http://2130706433/", "http://127.1/", "http://[::1]/", "https://example.local/", "https://user:pass@example.com/", "https://example.com:8000/"])
    func refusesUnsafeDestinations(url: String) {
        #expect(throws: ContentError.unsafeURL) { try PublicArticleURL.validate(url) }
    }
    @Test func redirectsPreserveExactQueryIdentityAndUseFinalURLForRelativeContent() async throws {
        let client = ScriptedArticleClient([
            .init(status: 302, mimeType: "text/html", location: "https://cdn.example.com/story", data: Data()),
            .init(status: 200, mimeType: "text/html", data: Data("<p>Body</p>".utf8))])
        let fetcher = DefaultContentFetcher(client: client, extract: stubExtraction)
        let exact = "https://example.com/event?instance_id=775218&view=day"
        let result = try await fetcher.fetch(url: exact)
        #expect(result.url == exact)
        #expect(result.title == "https://cdn.example.com/story")
        #expect(await client.requests.map(\.absoluteString) == [exact, "https://cdn.example.com/story"])
    }
    @Test func redirectToPrivateAddressNeverRequestsThatAddress() async throws {
        let client = ScriptedArticleClient([.init(status: 302, mimeType: "text/html", location: "http://127.0.0.1/private", data: Data())])
        let fetcher = DefaultContentFetcher(client: client, extract: stubExtraction)
        await #expect(throws: ContentError.unsafeURL) { try await fetcher.fetch(url: "https://example.com/") }
        #expect(await client.requests.count == 1)
    }
    @Test func redirectCountIsBounded() async throws {
        let client = ScriptedArticleClient(Array(repeating: .init(status: 302, mimeType: "text/html", location: "/again", data: Data()), count: 10))
        let fetcher = DefaultContentFetcher(client: client, extract: stubExtraction)
        await #expect(throws: ContentError.unavailable) { try await fetcher.fetch(url: "https://example.com/") }
        #expect(await client.requests.count == 6)
    }
    @Test func timeoutHasSafeTypedError() async throws {
        let fetcher = DefaultContentFetcher(client: ScriptedArticleClient([]), extract: stubExtraction)
        await #expect(throws: ContentError.timeout) { try await fetcher.fetch(url: "https://example.com/") }
        #expect(ContentError.timeout.errorDescription?.contains("example.com") == false)
    }
    @Test(arguments: [ArticleHTTPResponse(status: 403, mimeType: "text/html", data: Data()),
                      ArticleHTTPResponse(status: 200, mimeType: "application/pdf", data: Data())])
    func inaccessibleAndUnsupportedContentIsUnavailable(response: ArticleHTTPResponse) async {
        let fetcher = DefaultContentFetcher(client: ScriptedArticleClient([response]), extract: stubExtraction)
        await #expect(throws: ContentError.unavailable) { try await fetcher.fetch(url: "https://example.com/") }
    }
    @Test func oversizedResponseNeverReachesExtractor() async {
        let response = ArticleHTTPResponse(status: 200, mimeType: "text/html", data: Data(repeating: 65, count: DefaultContentFetcher.maximumBytes + 1))
        let fetcher = DefaultContentFetcher(client: ScriptedArticleClient([response]), extract: stubExtraction)
        await #expect(throws: ContentError.tooLarge) { try await fetcher.fetch(url: "https://example.com/") }
    }
    @Test func xPostsRequireRetrievedReadableContentRatherThanAnEmbedReference() async throws {
        let client = ScriptedArticleClient([.init(status: 200, mimeType: "text/html", data: Data("<p>Saved post text</p>".utf8))])
        let fetcher = DefaultContentFetcher(client: client, extract: stubExtraction)
        let url = "https://x.com/example/status/123456789?s=20"
        let result = try await fetcher.fetch(url: url)
        #expect(result.kind == .tweet)
        #expect(result.url == url && result.body == "<p>Saved post text</p>")
        #expect(await client.requests.map(\.absoluteString) == [url])
        #expect(!DefaultContentFetcher.isTweetURL(URL(string: "https://x.com/example/status/123/photos/1")!))
        #expect(!DefaultContentFetcher.isTweetURL(URL(string: "https://x.com/example")!))
    }
    @Test func cancellationPreventsRequests() async throws {
        let client = ScriptedArticleClient([])
        let fetcher = DefaultContentFetcher(client: client, extract: stubExtraction)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await fetcher.fetch(url: "https://example.com/")
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await client.requests.isEmpty)
    }

    @Test func nativeImageInliningCachesSmallRastersAndRemovesExcessRemoteSources() async throws {
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=")!
        #expect(DefaultContentFetcher.isSafeRaster(png, mimeType: "image/png"))
        let html = "<p>Body</p>" + (1...5).map { "<img src=\"https://example.com/image\($0).png\" alt=\"Image \($0)\">" }.joined()
        let client = ScriptedArticleClient([.init(status: 200, mimeType: "text/html", data: Data(html.utf8))] + Array(repeating: .init(status: 200, mimeType: "image/png", data: png), count: 3))
        let result = try await DefaultContentFetcher(client: client, extract: stubExtraction).fetch(url: "https://example.com/story")
        #expect(result.body.components(separatedBy: "data:image/png;base64,").count - 1 == 3)
        #expect(!result.body.contains("src=\"https:"))
        #expect(result.body.contains("alt=\"Image 5\""))
        #expect(await client.requests.count == 4)
    }
    @Test func imagePrivateRedirectAndActiveTypeAreSuppressed() async throws {
        let html = "<p>Body</p><img src=\"https://example.com/a.png\" alt=\"A\"><img src=\"https://example.com/b.svg\" alt=\"B\">"
        let client = ScriptedArticleClient([
            .init(status: 200, mimeType: "text/html", data: Data(html.utf8)),
            .init(status: 302, mimeType: "text/html", location: "http://127.0.0.1/secret", data: Data()),
            .init(status: 200, mimeType: "image/svg+xml", data: Data("<svg onload='alert(1)'/>".utf8))])
        let result = try await DefaultContentFetcher(client: client, extract: stubExtraction).fetch(url: "https://example.com/story")
        #expect(!result.body.contains("src="))
        #expect(result.body.contains("alt=\"A\"") && result.body.contains("alt=\"B\""))
        #expect(await client.requests.count == 3)
        #expect(!DefaultContentFetcher.isSafeRaster(Data("<svg/>".utf8), mimeType: "image/png"))
    }

    @Test("Public X metadata yields sanitized saved text and a media placeholder", .enabled(if: ProcessInfo.processInfo.environment["LATER_TEST_WEBKIT"] == "1"), .timeLimit(.minutes(1)))
    @MainActor func publicXMetadata() async throws {
        #if os(macOS)
        _ = NSApplication.shared
        #endif
        let html = """
        <html><head><title>Example on X</title>
        <meta property="og:description" content="A short public post saved for reading.">
        <meta property="og:image" content="https://pbs.twimg.com/media/fixture.png">
        </head><body><script>document.body.innerHTML='unsafe'</script></body></html>
        """
        let identity = "https://x.com/example/status/123456789?s=20"
        let client = ScriptedArticleClient([.init(status: 200, mimeType: "text/html", data: Data(html.utf8)),
                                            .init(status: 404, mimeType: "text/html", data: Data())])
        let fetcher = DefaultContentFetcher(client: client,
            extract: { html, source, url in try await HTMLArticleExtractor().extract(html: html, sourceURL: source, identity: url) })
        let saved = try await fetcher.fetch(url: identity)
        #expect(saved.kind == .tweet)
        #expect(saved.body.contains("A short public post saved for reading."))
        #expect(!saved.body.contains("unsafe"))
        #expect(saved.missingMedia == 1)
        #expect(!saved.body.contains("src=\"https:"))
    }

    // A host WebKit process is required. These tests use only synthetic HTML and
    // are opt-in so ordinary sandboxed package tests do not hang on UI services.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LATER_TEST_WEBKIT"] == "1"))
    @MainActor func realDOMPreservesArticleStructureAndSanitizesExecutableMarkup() async throws {
        #if os(macOS)
        _ = NSApplication.shared
        #endif
        let html = """
        <html><head><title>Forest report</title><base href="https://attacker.invalid/"></head><body>
        <nav>Navigation noise</nav><article><h1>Forest report</h1><h2>Changing seasons</h2>
        <p>The forest changes through the seasons. Researchers describe the canopy and its wildlife in careful detail, with observations from many sites.</p>
        <p>A second paragraph explains the findings and <a href="/source?x=1">source material</a>. The evidence is available for all readers to explore.</p>
        <figure><img src="/canopy.jpg" alt="Forest canopy" onerror="window.evil=true"><figcaption>A canopy.</figcaption></figure>
        <script>document.body.innerHTML='SOURCE SCRIPT EXECUTED';</script><iframe src="https://example.com/tracker"></iframe>
        <a href="javascript:alert(1)">Danger</a><img src="http://127.0.0.1/secret"><form><input value="secret"></form>
        </article></body></html>
        """
        let result = try await HTMLArticleExtractor().extract(html: html, sourceURL: URL(string: "https://example.com/article")!, identity: "https://example.com/article?exact=1")
        #expect(result.url.hasSuffix("?exact=1"))
        #expect(result.body.contains("<h2>Changing seasons</h2>"))
        #expect(result.body.contains("<p>"))
        #expect(result.body.contains("https://example.com/source?x=1"))
        #expect(result.body.contains("https://example.com/canopy.jpg"))
        for forbidden in ["<script", "<iframe", "<form", "onerror", "javascript:", "127.0.0.1", "SOURCE SCRIPT EXECUTED", "Navigation noise", "attacker.invalid"] {
            #expect(!result.body.contains(forbidden))
        }
    }
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LATER_TEST_WEBKIT"] == "1"))
    @MainActor func shortEventAndPrintRecipeKeepEssentialStructuredContent() async throws {
        #if os(macOS)
        _ = NSApplication.shared
        #endif
        let event = """
        <html><head><title>Neighborhood walk</title></head><body><nav>Navigation noise</nav><article>
        <h1>Neighborhood walk</h1><div class="ai1ec-single-event"><div class="ai1ec-event-details"><div class="ai1ec-time">When: September 5, 2026 at 10 AM</div><div class="ai1ec-location">Where: Liberty Plaza, 2701 Alki SW</div></div></div>
        <blockquote><p>Join our neighborhood dachshund walk every Saturday morning. Meet by the statue and bring your short-legged friends.</p></blockquote>
        </article><section id="comments">Comments noise</section></body></html>
        """
        let recipe = """
        <html><head><title>Taco bowls</title></head><body><nav>Navigation noise</nav><div class="wprm-print-recipe"><div class="wprm-recipe">
        <h2 class="wprm-recipe-name">Taco bowls</h2><div class="wprm-recipe-ingredients-container"><h3>Ingredients</h3><ul><li>1 cup rice</li><li>2 cups black beans</li></ul></div>
        <div class="wprm-recipe-instructions-container"><h3>Instructions</h3><ol><li>Cook rice until fluffy.</li><li>Add beans and assemble the bowls.</li></ol></div></div></div></body></html>
        """
        let extractor = HTMLArticleExtractor()
        let e = try await extractor.extract(html: event, sourceURL: URL(string: "https://example.com/event")!, identity: "event")
        #expect(e.body.contains("September 5, 2026")); #expect(e.body.contains("2701 Alki SW")); #expect(e.body.contains("dachshund walk"))
        #expect(!e.body.contains("Comments noise")); #expect(!e.body.contains("Navigation noise"))
        let r = try await extractor.extract(html: recipe, sourceURL: URL(string: "https://example.com/recipe")!, identity: "recipe")
        #expect(r.body.contains("<li>1 cup rice</li>")); #expect(r.body.contains("<h3>Instructions</h3>"))
        #expect(r.body.contains("assemble the bowls")); #expect(!r.body.contains("Navigation noise"))
    }
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LATER_TEST_WEBKIT"] == "1"))
    @MainActor func emptyAndOversizedDOMFailSafely() async throws {
        #if os(macOS)
        _ = NSApplication.shared
        #endif
        let extractor = HTMLArticleExtractor(), url = URL(string: "https://example.com/")!
        await #expect(throws: ContentError.unavailable) { try await extractor.extract(html: "<html><body></body></html>", sourceURL: url, identity: url.absoluteString) }
        await #expect(throws: ContentError.extraction) { try await extractor.extract(html: String(repeating: "<span>x</span>", count: 20001), sourceURL: url, identity: url.absoluteString) }
        await #expect(throws: ContentError.timeout) { try await extractor.extract(html: "<p>Hello</p>", sourceURL: url, identity: url.absoluteString, timeout: 0.00001) }
    }
}
