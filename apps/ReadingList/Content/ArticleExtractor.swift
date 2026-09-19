import Foundation
import WebKit

/// Parsing uses Apple's real DOM in an empty, nonpersistent WebView. Source HTML is
/// only ever passed as a string argument to DOMParser, never loaded as a page.
struct HTMLArticleExtractor: Sendable {
    static let version = "readability-0.6.0+dompurify-3.4.15+later-1"
    @MainActor func extract(html: String, sourceURL: URL, identity: String, timeout: TimeInterval = 8) async throws -> ContentSnapshot {
        try Task.checkCancellation()
        guard html.utf8.count <= DefaultContentFetcher.maximumBytes else { throw ContentError.tooLarge }
        let operation = ExtractionOperation(html: html, sourceURL: sourceURL, identity: identity)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { operation.start(timeout: timeout, continuation: $0) }
        } onCancel: { Task { @MainActor in operation.finish(.failure(CancellationError())) } }
    }
}

@MainActor private final class ExtractionOperation: NSObject, WKNavigationDelegate {
    let html: String
    let sourceURL: URL
    let identity: String
    var webView: WKWebView?
    var continuation: CheckedContinuation<ContentSnapshot, Error>?
    var timer: Task<Void, Never>?
    var completed = false
    init(html: String, sourceURL: URL, identity: String) {
        self.html = html; self.sourceURL = sourceURL; self.identity = identity
    }
    func start(timeout: TimeInterval, continuation: CheckedContinuation<ContentSnapshot, Error>) {
        guard !completed else { continuation.resume(throwing: CancellationError()); return }
        self.continuation = continuation
        timer = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(max(0.001, timeout) * 1_000_000_000)) }
            catch { return }
            self?.finish(.failure(ContentError.timeout))
        }
        // A persistent compiled rule contains no article or personal data.
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "LaterExtractionNoNetwork-v1",
            encodedContentRuleList: "[{\"trigger\":{\"url-filter\":\".*\"},\"action\":{\"type\":\"block\"}}]") { [self] rules, error in
            guard !completed else { return }
            guard let rules, error == nil else { finish(.failure(ContentError.extraction)); return }
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            configuration.userContentController.add(rules)
            let webView = WKWebView(frame: .zero, configuration: configuration)
            self.webView = webView; webView.navigationDelegate = self
            webView.loadHTMLString("<html><head><meta http-equiv='Content-Security-Policy' content=\"default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval'; base-uri 'none'; form-action 'none'\"></head><body></body></html>", baseURL: nil)
        }
    }
    func finish(_ result: Result<ContentSnapshot, Error>) {
        guard !completed else { return }; completed = true
        timer?.cancel(); timer = nil
        webView?.stopLoading(); webView?.navigationDelegate = nil; webView = nil
        continuation?.resume(with: result); continuation = nil
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let script = BundledReaderScripts.readability + "\n" + BundledReaderScripts.purify + "\n" + Self.extractionScript
        webView.callAsyncJavaScript(script, arguments: ["html": html, "sourceURL": sourceURL.absoluteString], in: nil, in: .page) { [self] result in
            guard !completed else { return }
            switch result {
            case .failure: finish(.failure(ContentError.extraction))
            case .success(let value):
                guard let value = value as? [String: Any], let body = value["body"] as? String, !body.isEmpty else {
                    finish(.failure(ContentError.unavailable)); return
                }
                finish(.success(ContentSnapshot(url: identity, title: value["title"] as? String,
                    byline: value["byline"] as? String, publishedDate: value["publishedDate"] as? String,
                    body: body, extractorVersion: HTMLArticleExtractor.version)))
            }
        }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(.failure(ContentError.extraction)) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(.failure(ContentError.extraction)) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { finish(.failure(ContentError.extraction)) }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(navigationAction.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
    }
    static let extractionScript = #"""
const doc = new DOMParser().parseFromString(html, 'text/html');
if (doc.getElementsByTagName('*').length > 20000) throw new Error('node limit');
doc.querySelectorAll('base').forEach(n => n.remove());
const base = doc.createElement('base'); base.href = sourceURL; doc.head.prepend(base);
// Remove only
// non-content controls before scoring, including the calendar's duplicate hidden dates.
doc.querySelectorAll('button, [role="button"], [hidden], [aria-hidden="true"], .ai1ec-hidden').forEach(n => n.remove());
let article;
const event = doc.querySelector('.ai1ec-single-event');
const descriptions = [];
if (event) {
    let sibling = event.nextElementSibling;
    while (sibling && ['P', 'BLOCKQUOTE'].includes(sibling.tagName)) { descriptions.push(sibling); sibling = sibling.nextElementSibling; }
}
const recipe = doc.querySelector('.wprm-print-recipe .wprm-recipe');
if (recipe && recipe.querySelector('.wprm-recipe-ingredients-container') && recipe.querySelector('.wprm-recipe-instructions-container')) {
    // WP Recipe Maker's print card is already a structured article. Readability
    // intentionally prunes its dense ingredient lists; preserve these named fields.
    const body = doc.createElement('article');
    for (const selector of ['.wprm-recipe-image', '.wprm-recipe-summary', '.wprm-recipe-times-container', '.wprm-recipe-servings-container', '.wprm-recipe-ingredients-container', '.wprm-recipe-instructions-container', '.wprm-recipe-notes-container']) {
        const node = recipe.querySelector(selector); if (node) body.append(node.cloneNode(true));
    }
    article = { title: recipe.querySelector('.wprm-recipe-name')?.textContent || doc.title, content: body.innerHTML };
} else if (event && event.querySelector('.ai1ec-time') && event.querySelector('.ai1ec-location') && descriptions.length) {
    // All-in-One Event Calendar exposes explicit fields followed by the event
    // description; keeping them together avoids losing very short announcements.
    const body = doc.createElement('article');
    for (const selector of ['.ai1ec-time', '.ai1ec-location', '.ai1ec-cost']) {
        const node = event.querySelector(selector); if (node) body.append(node.cloneNode(true));
    }
    descriptions.forEach(node => body.append(node.cloneNode(true)));
    article = { title: doc.title, content: body.innerHTML };
} else {
    article = new Readability(doc, { charThreshold: 80, maxElemsToParse: 20000 }).parse();
}
if (!article || !article.content) return null;
// The sanitizer owns the final DOM. Resolve URLs in its attribute hook, then
// serialize without mutating the sanitized tree.
DOMPurify.addHook('uponSanitizeAttribute', (node, data) => {
    if (data.attrName !== 'href' && data.attrName !== 'src') return;
    try {
        const u = new URL(data.attrValue, sourceURL);
        const host = u.hostname.toLowerCase().replace(/\.$/, '');
        const privateHost = !host.includes('.') || /(^|\.)(localhost|local|internal|home|test|invalid)$/.test(host)
          || /^(0|10|127|169\.254|192\.168|172\.(1[6-9]|2\d|3[01])|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])|22[4-9]|23\d|24\d|25[0-5])\./.test(host)
          || host.includes(':');
        if (!['http:', 'https:'].includes(u.protocol) || u.username || u.password || privateHost) data.keepAttr = false;
        else data.attrValue = u.href;
    } catch (_) { data.keepAttr = false; }
});
const clean = DOMPurify.sanitize(article.content, {
    ALLOWED_TAGS: ['article','section','div','p','br','hr','h1','h2','h3','h4','h5','h6','blockquote','pre','code','strong','b','em','i','u','s','del','sup','sub','ul','ol','li','dl','dt','dd','a','img','figure','figcaption','table','thead','tbody','tfoot','tr','th','td','caption','span','time'],
    ALLOWED_ATTR: ['href','src','alt','title','width','height','colspan','rowspan','datetime'],
    ALLOW_DATA_ATTR: false, ALLOW_ARIA_ATTR: false, RETURN_DOM: true
});
if ((clean.textContent || '').trim().length < 40) return null;
const body = clean.innerHTML;
if (body.length > 1500000) throw new Error('output limit');
return { body, title: (article.title || '').slice(0, 1000), byline: (article.byline || '').slice(0, 1000), publishedDate: (article.publishedTime || '').slice(0, 100) };
"""#
}
