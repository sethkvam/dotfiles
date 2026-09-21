import SwiftUI
import WebKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Official remote embed; never shares a WebView or data store with saved articles.
struct XEmbedView: View {
    let urlString: String
    let reloadToken: UUID
    @State private var status = "loading"
    @State private var retry = UUID()
    @State private var height: CGFloat = 520
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if status == "loading" { ProgressView("Loading live post…") }
            if status == "failed" {
                Text("X could not display this post. It may be unavailable, restricted, or offline. Open the original to continue.")
                    .foregroundStyle(.secondary).accessibilityIdentifier("embed-failure")
                Button("Reload live post") { status = "loading"; retry = UUID() }
            }
            XEmbedRepresentable(url: urlString, status: $status, height: $height)
                .id(retry)
                .frame(height: status == "failed" ? 0 : min(4000, max(220, height)))
                .opacity(status == "failed" ? 0 : 1)
        }
        .onChange(of: reloadToken) { _, _ in status = "loading"; retry = UUID() }
    }
}

@MainActor final class XEmbedCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    var status: Binding<String>
    var height: Binding<CGFloat>
    var loaded = false
    var timeout: Task<Void, Never>?
    init(status: Binding<String>, height: Binding<CGFloat>) { self.status = status; self.height = height }
    func make(url: String) -> WKWebView {
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent()
        c.userContentController.add(self, name: "embedState")
#if os(macOS)
        let v = ReadingWebView(frame: .zero, configuration: c)
#else
        let v = WKWebView(frame: .zero, configuration: c)
#endif
        v.navigationDelegate = self; v.uiDelegate = self
#if os(iOS)
        v.scrollView.isScrollEnabled = false
#endif
        v.loadHTMLString(XEmbedDocument.html(url), baseURL: URL(string: "https://platform.twitter.com"))
        timeout = Task { [weak self, weak v] in
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            guard let self, !self.loaded else { return }
            self.status.wrappedValue = "failed"; v?.stopLoading()
        }
        return v
    }
    func stop(_ view: WKWebView) {
        timeout?.cancel(); timeout = nil
        view.stopLoading(); view.configuration.userContentController.removeScriptMessageHandler(forName: "embedState")
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let value = message.body as? [String: Any],
              let state = value["state"] as? String, ["ready", "failed"].contains(state) else { return }
        loaded = true; timeout?.cancel(); status.wrappedValue = state
        if let number = value["height"] as? Double, number.isFinite { height.wrappedValue = min(4000, max(220, number + 16)) }
    }
    private func open(_ url: URL) {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.user == nil, url.password == nil else { return }
#if os(macOS)
        NSWorkspace.shared.open(url)
#else
        UIApplication.shared.open(url)
#endif
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if action.navigationType == .linkActivated || action.targetFrame == nil {
            open(url); decisionHandler(.cancel); return
        }
        let allowed = url.absoluteString == "about:blank" ||
            (url.scheme == "https" && ["platform.twitter.com", "syndication.twitter.com"].contains(url.host ?? ""))
        decisionHandler(allowed ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { status.wrappedValue = "failed"; timeout?.cancel() }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { status.wrappedValue = "failed"; timeout?.cancel() }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { open(url) }; return nil
    }
}
#if os(macOS)
private struct XEmbedRepresentable: NSViewRepresentable {
    let url: String; @Binding var status: String; @Binding var height: CGFloat
    func makeCoordinator() -> XEmbedCoordinator { XEmbedCoordinator(status: $status, height: $height) }
    func makeNSView(context: Context) -> WKWebView { context.coordinator.make(url: url) }
    func updateNSView(_ view: WKWebView, context: Context) {}
    static func dismantleNSView(_ view: WKWebView, coordinator: XEmbedCoordinator) { coordinator.stop(view) }
}
#else
private struct XEmbedRepresentable: UIViewRepresentable {
    let url: String; @Binding var status: String; @Binding var height: CGFloat
    func makeCoordinator() -> XEmbedCoordinator { XEmbedCoordinator(status: $status, height: $height) }
    func makeUIView(context: Context) -> WKWebView { context.coordinator.make(url: url) }
    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: XEmbedCoordinator) { coordinator.stop(view) }
}
#endif

enum XEmbedDocument {
    static func postID(_ url: String) -> String? {
        guard let parsed = URL(string: url), ["http", "https"].contains(parsed.scheme?.lowercased() ?? ""),
              parsed.user == nil, parsed.password == nil,
              ["x.com","www.x.com","twitter.com","www.twitter.com"].contains(parsed.host?.lowercased() ?? "") else { return nil }
        let parts = parsed.path.split(separator: "/")
        guard parts.count == 3, parts[1] == "status", parts[2].allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return String(parts[2])
    }
    static func html(_ url: String) -> String {
        guard let id = postID(url) else { return "" }
        let nonce = UUID().uuidString
        return """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'nonce-\(nonce)' https://platform.twitter.com; style-src 'unsafe-inline'; img-src https: data:; frame-src https://platform.twitter.com https://syndication.twitter.com; connect-src https://platform.twitter.com https://syndication.twitter.com; base-uri 'none'; form-action 'none'">
        <style>body{margin:0} .twitter-tweet{margin:0!important}</style></head><body><div id="tweet"></div>
        <script nonce="\(nonce)">
        function report(state,height){window.webkit.messageHandlers.embedState.postMessage({state:state,height:height||0});}
        const script=document.createElement('script');script.src='https://platform.twitter.com/widgets.js';
        script.onerror=()=>report('failed');
        script.onload=()=>{if(!window.twttr?.widgets){report('failed');return;}
        twttr.widgets.createTweet('\(id)',document.getElementById('tweet'),{dnt:true,conversation:'none'})
          .then(el=>report(el?'ready':'failed',el?.offsetHeight)).catch(()=>report('failed'));};
        document.head.appendChild(script);
        </script></body></html>
        """
    }
}
