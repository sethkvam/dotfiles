import SwiftUI
import WebKit
#if os(macOS)
import AppKit
#endif

/// The reading surface for a selected library item. Content is kept separate
/// from the decision controls so cached article rendering never hides the
/// actions that change the item's state.
struct ReaderContentPane: View {
    @Bindable var model: LibraryModel
    let item: LibraryItem
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var articleHeight: CGFloat = 520

    private var reply: ContentReply? { model.contentURL == item.url ? model.content : nil }
    private var snapshot: ContentSnapshot? { reply?.snapshot }
    private var status: ContentStatus? { reply?.fetch?.status }

    var body: some View {
        let generation = model.accountGeneration
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    readerHeader
                    if let error = model.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ItemNotesSection(model: model, item: item)
                    contentSurface
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(minHeight: 0, maxHeight: .infinity)
            .clipped()
            VStack(spacing: 0) {
                Divider()
                ReaderDecisionControls(model: model, item: item, generation: generation, close: close)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity)
            }
            .background(.regularMaterial)
            .layoutPriority(1)
        }
        .navigationTitle("Reader")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: item.url + "\u{0}" + String(generation)) {
            await model.loadContent(for: item, expectedGeneration: generation)
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: status)
    }

    private var readerHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(snapshot?.title.flatMap { $0.isEmpty ? nil : $0 } ?? (snapshot?.kind == .tweet && item.title == nil ? "Post on X" : item.displayTitle))
                        .font(.largeTitle.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Text(snapshot?.byline.flatMap { $0.isEmpty ? nil : $0 } ?? item.domain)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                #if os(iOS)
                Button(action: close) {
                    Image(systemName: "xmark.circle.fill").font(.title2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close reader")
                #endif
            }
            HStack(spacing: 12) {
                Label(item.domain, systemImage: "globe")
                Text(item.latestDate.formatted(date: .abbreviated, time: .shortened))
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            Text(item.url)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .lineLimit(2)
            if let publishedDate = snapshot?.publishedDate, !publishedDate.isEmpty {
                Label("Published \(publishedDate)", systemImage: "calendar")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let fetchedAt = snapshot?.fetchedAt, snapshot?.kind == .article {
                Text("Saved copy fetched \(fetchedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message = reply?.fetch?.message, !message.isEmpty {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            Button { model.open(item) } label: {
                Label("Open original", systemImage: "safari")
            }
            .buttonStyle(.bordered)
            .tint(Color("ReadingAccent"))
            .accessibilityIdentifier("open-original-button")
            .keyboardShortcut("o", modifiers: .command)
            CategoryAssignmentMenu(model: model, item: item)
        }
    }

    @ViewBuilder private var contentSurface: some View {
        if !model.canMutate {
            Text("The reader is paused while your account is unavailable. Reconnect to continue.")
                .foregroundStyle(.secondary)
        } else if let snapshot {
            if snapshot.kind == .tweet {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Live embed · loaded from X", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color("ReadingAccent"))
                    XEmbedView(urlString: snapshot.url)
                        .frame(minHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .accessibilityIdentifier("x-live-embed")
                }
            } else {
                if status == .stale {
                    statusBanner("Saved copy · refresh available", systemImage: "clock.arrow.circlepath", color: .orange)
                } else if status == .loading {
                    statusBanner("Refreshing saved copy…", systemImage: "arrow.clockwise", color: .secondary)
                }
                ArticleWebView(html: snapshot.body, baseURL: URL(string: snapshot.url), height: $articleHeight)
                    .id(dynamicTypeSize)
                    .frame(height: max(260, articleHeight))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .accessibilityIdentifier("article-content")
            }
        } else {
            switch status {
            case .loading, nil:
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Preparing a private reading copy…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 260)
                .accessibilityIdentifier("content-loading")
            case .failure:
                contentFailure("The saved copy could not be loaded.")
            case .unavailable:
                contentFailure("A reading copy is unavailable for this link.")
            case .ready, .stale:
                contentFailure("The reading copy is not ready yet.")
            }
        }
    }

    private func contentFailure(_ message: String) -> some View {
        let generation = model.accountGeneration
        return VStack(alignment: .leading, spacing: 12) {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(reply?.fetch?.message ?? "You can retry the download or open the original link.")
                .foregroundStyle(.secondary)
            Button { Task { await model.loadContent(for: item, refresh: true, expectedGeneration: generation) } } label: {
                Label("Retry", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.borderedProminent)
            .tint(Color("ReadingAccent"))
            .accessibilityIdentifier("content-retry-button")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("content-failure")
    }

    private func statusBanner(_ text: String, systemImage: String, color: Color) -> some View {
        Label(text, systemImage: systemImage)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(color.opacity(colorScheme == .dark ? 0.22 : 0.12), in: Capsule())
    }
}

struct ReaderDecisionControls: View {
    @Bindable var model: LibraryModel
    let item: LibraryItem
    let generation: UInt64
    let close: () -> Void

    private var refreshDisabled: Bool {
        return !model.canMutate || model.isBusy
            || (model.contentURL == item.url && model.content?.fetch?.status == .loading)
    }

    var body: some View {
        Group {
#if os(macOS)
            HStack(spacing: 10) { decisionButtons; Spacer(minLength: 0); refreshButton }
#else
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { decisionButtons; Spacer(minLength: 0); refreshButton }
                VStack(spacing: 8) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { decisionButtons }
                        VStack(spacing: 8) { decisionButtons }
                    }
                    refreshButton
                }
            }
#endif
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
    @ViewBuilder private var decisionButtons: some View {
        if item.state == .unread {
            Button { decide(.read) } label: { Label("Mark read", systemImage: "checkmark").fixedSize() }
                .accessibilityIdentifier("mark-read-button")
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model.isBusy || !model.canMutate)
            Button { decide(.dismissed) } label: { Label("Dismiss", systemImage: "minus.circle").fixedSize() }
                .accessibilityIdentifier("dismiss-button")
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(model.isBusy || !model.canMutate)
        } else {
            Button { decide(.unread) } label: { Label("Restore", systemImage: "arrow.uturn.backward").fixedSize() }
                .accessibilityIdentifier("restore-button")
                .disabled(model.isBusy || !model.canMutate)
        }
    }
    @ViewBuilder private var refreshButton: some View {
        if !item.isText { Button { Task { await model.loadContent(for: item, refresh: true, expectedGeneration: generation) } } label: {
            Label("Refresh", systemImage: "arrow.clockwise").fixedSize()
        }.accessibilityIdentifier("content-refresh-button").disabled(refreshDisabled) }
    }

    private func decide(_ state: ReadingState) {
        Task {
            await model.decide(item, state: state, expectedGeneration: generation)
            if model.accountGeneration == generation && model.errorMessage == nil { close() }
        }
    }
}

private struct ArticleWebView: View {
    let html: String
    let baseURL: URL?
    @Binding var height: CGFloat
    var body: some View { ArticleWebViewRepresentable(html: html, baseURL: baseURL, height: $height) }
}

#if os(iOS)
private struct ArticleWebViewRepresentable: UIViewRepresentable {
    let html: String; let baseURL: URL?; @Binding var height: CGFloat
    func makeUIView(context: Context) -> WKWebView { makeWebView(context.coordinator) }
    func updateUIView(_ view: WKWebView, context: Context) { context.coordinator.height = $height; context.coordinator.loadIfNeeded(html: Self.document(html), baseURL: baseURL, in: view) }
    func makeCoordinator() -> Coordinator { Coordinator() }
    private func makeWebView(_ coordinator: Coordinator) -> WKWebView {
        let config = WKWebViewConfiguration(); config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: config); view.navigationDelegate = coordinator; view.scrollView.isScrollEnabled = false
        view.isOpaque = false; view.backgroundColor = .clear; return view
    }
    private static func document(_ body: String) -> String { ReaderHTML.document(body) }
    final class Coordinator: NSObject, WKNavigationDelegate {
        var loadedHTML: String?
        var expectedBaseURL: URL?
        var height: Binding<CGFloat>?
        func loadIfNeeded(html: String, baseURL: URL?, in view: WKWebView) { if loadedHTML != html { loadedHTML = html; expectedBaseURL = baseURL; view.loadHTMLString(html, baseURL: baseURL) } }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { webView.evaluateJavaScript("document.documentElement.scrollHeight") { [weak self] value, _ in if let height = value as? Double { self?.height?.wrappedValue = CGFloat(height) } } }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) { if action.navigationType == .linkActivated, let url = action.request.url, ["http", "https"].contains(url.scheme?.lowercased()) { UIApplication.shared.open(url); decisionHandler(.cancel) } else { decisionHandler((action.navigationType == .other && (action.request.url?.absoluteString == "about:blank" || action.request.url == expectedBaseURL)) ? .allow : .cancel) } }
    }
}
#else
/// The surrounding SwiftUI reader owns scrolling; avoid trapping wheel events in
/// the full-height WebKit document. Links and text selection still use WebKit.
final class ReadingWebView: WKWebView {
    override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
}

private struct ArticleWebViewRepresentable: NSViewRepresentable {
    let html: String; let baseURL: URL?; @Binding var height: CGFloat
    func makeNSView(context: Context) -> WKWebView { makeWebView(context.coordinator) }
    func updateNSView(_ view: WKWebView, context: Context) { context.coordinator.height = $height; context.coordinator.loadIfNeeded(html: Self.document(html), baseURL: baseURL, in: view) }
    func makeCoordinator() -> Coordinator { Coordinator() }
    private func makeWebView(_ coordinator: Coordinator) -> WKWebView { let config = WKWebViewConfiguration(); config.websiteDataStore = .nonPersistent(); config.defaultWebpagePreferences.allowsContentJavaScript = false; let view = ReadingWebView(frame: .zero, configuration: config); view.navigationDelegate = coordinator; view.setValue(false, forKey: "drawsBackground"); return view }
    private static func document(_ body: String) -> String { ReaderHTML.document(body) }
    final class Coordinator: NSObject, WKNavigationDelegate {
        var loadedHTML: String?
        var expectedBaseURL: URL?
        var height: Binding<CGFloat>?
        func loadIfNeeded(html: String, baseURL: URL?, in view: WKWebView) { if loadedHTML != html { loadedHTML = html; expectedBaseURL = baseURL; view.loadHTMLString(html, baseURL: baseURL) } }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { webView.evaluateJavaScript("document.documentElement.scrollHeight") { [weak self] value, _ in if let height = value as? Double { self?.height?.wrappedValue = CGFloat(height) } } }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) { if action.navigationType == .linkActivated, let url = action.request.url, ["http", "https"].contains(url.scheme?.lowercased()) { NSWorkspace.shared.open(url); decisionHandler(.cancel) } else { decisionHandler((action.navigationType == .other && (action.request.url?.absoluteString == "about:blank" || action.request.url == expectedBaseURL)) ? .allow : .cancel) } }
    }
}
#endif

private enum ReaderHTML {
    static func document(_ body: String) -> String {
        """
        <!doctype html><html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src 'none'; connect-src 'none'; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'">
        <style>:root { color-scheme: light dark; } body { font: -apple-system-body; line-height: 1.55; margin: 0; padding: 4px; overflow-wrap: anywhere; } img { max-width: 100%; height: auto; border-radius: 10px; } a { color: #16834b; } h1,h2,h3 { line-height: 1.2; } pre { white-space: pre-wrap; }</style>
        </head><body>\(body)</body></html>
        """
    }
}
