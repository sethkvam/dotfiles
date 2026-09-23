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
    let scrollAnchor: Binding<String?>
    let scrollOffset: Binding<CGFloat>
    let close: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var articleHeight: CGFloat = 520
    @State private var embedReload = UUID()
    @State private var notesRequest: UUID?

    private var reply: ContentReply? { model.contentURL == item.url ? model.content : nil }
    private var snapshot: ContentSnapshot? { reply?.snapshot }
    private var status: ContentStatus? { reply?.fetch?.status }

    init(model: LibraryModel, item: LibraryItem, scrollAnchor: Binding<String?> = .constant(nil),
         scrollOffset: Binding<CGFloat> = .constant(0),
         close: @escaping () -> Void) {
        _model = Bindable(model)
        self.item = item
        self.scrollAnchor = scrollAnchor
        self.scrollOffset = scrollOffset
        self.close = close
    }

    var body: some View {
        let generation = model.accountGeneration
        VStack(spacing: 0) {
#if os(macOS)
            ViewThatFits(in: .horizontal) {
                readerToolbar(compact: false, generation: generation)
                readerToolbar(compact: true, generation: generation)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(.bar)
            Divider()
#endif
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
#if os(macOS)
                    ReaderScrollOffset(position: scrollOffset)
                        .frame(height: 0).accessibilityHidden(true)
#endif
                    readerHeader.id("heading")
                    SummaryTitleActions(model: model, item: item).id("title-actions")
                    if let error = model.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    contentSurface.id("content")
#if os(macOS)
                    if snapshot != nil && item.state == .unread {
                        ReaderDecisionControls(model: model, item: item, generation: generation,
                            close: close, endOnly: true)
                            .id("article-end")
                    }
#endif
                    if model.canMutate, XEmbedDocument.postID(item.url) != nil {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Label("Live post · loaded from X", systemImage: "dot.radiowaves.left.and.right")
                                    .font(.headline)
                                Spacer()
                                Button("Reload live post") { embedReload = UUID() }
                            }
                            Text("Requires internet. Your downloaded copy stays available above.")
                                .font(.caption).foregroundStyle(.secondary)
                            XEmbedView(urlString: item.url, reloadToken: embedReload)
                                .id(item.url + "\u{0}" + String(generation))
                                .accessibilityIdentifier("x-live-embed")
                        }
                    }
                    ItemNotesSection(model: model, item: item, expandRequest: notesRequest).id("notes")
                    readerDetails.id("details")
                }
                .scrollTargetLayout()
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
#if os(macOS)
            .scrollPosition(id: scrollAnchor)
            .accessibilityIdentifier("reader-pane")
#endif
            .frame(minHeight: 0, maxHeight: .infinity)
            .clipped()
#if os(iOS)
            VStack(spacing: 0) {
                Divider()
                ReaderDecisionControls(model: model, item: item, generation: generation, close: close)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity)
            }
            .background(.regularMaterial)
            .layoutPriority(1)
#endif
        }
        .navigationTitle("Reader")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    if snapshot != nil {
                        Button("Refresh saved copy", systemImage: "arrow.clockwise") {
                            Task { await model.loadContent(for: item, refresh: true, expectedGeneration: generation) }
                        }
                        .disabled(!model.canMutate || model.isBusy || status == .loading)
                        .accessibilityIdentifier("content-refresh-button")
                        Button("Remove download", systemImage: "trash", role: .destructive) {
                            Task { await model.removeDownload(for: item, expectedGeneration: generation) }
                        }
                        .accessibilityIdentifier("remove-download-button")
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Reader actions")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Close") { close() }
                    .accessibilityLabel("Close reader")
            }
        }
        #endif
        .task(id: item.url + "\u{0}" + String(generation)) {
            if model.contentURL != item.url || model.content == nil {
                await model.loadContent(for: item, expectedGeneration: generation)
            }
        }
    }

#if os(macOS)
    private func readerToolbar(compact: Bool, generation: UInt64) -> some View {
        HStack(spacing: 8) {
            CategoryAssignmentMenu(model: model, item: item, compactLabel: compact).fixedSize()
            Button("Notes", systemImage: "note.text") {
                notesRequest = UUID()
                scrollAnchor.wrappedValue = "notes"
            }
            .labelStyle(.iconOnly)
            .help("Notes")
            .accessibilityIdentifier("reader-notes-button")
            Spacer(minLength: 0)
            ReaderDecisionControls(model: model, item: item, generation: generation,
                close: close, primaryOnly: compact)
            Menu {
                if compact && item.state == .unread {
                    Button("Dismiss", systemImage: "minus.circle") { decide(.dismissed, generation: generation) }
                        .accessibilityIdentifier("dismiss-button")
                }
                if compact {
                    Button("Refresh saved copy", systemImage: "arrow.clockwise") {
                        Task { await model.loadContent(for: item, refresh: true, expectedGeneration: generation) }
                    }
                    .accessibilityIdentifier("content-refresh-button")
                }
                Button("Open original", systemImage: "safari") { model.open(item) }
                if snapshot != nil {
                    Button("Remove download", systemImage: "trash", role: .destructive) {
                        Task { await model.removeDownload(for: item, expectedGeneration: generation) }
                    }.accessibilityIdentifier("remove-download-button")
                }
            } label: {
                if compact {
                    Image(systemName: "ellipsis.circle").accessibilityLabel("More actions")
                } else {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
                .help("More actions")
                .accessibilityIdentifier("reader-more-actions")
        }
    }

    private func decide(_ state: ReadingState, generation: UInt64) {
        Task {
            await model.decide(item, state: state, expectedGeneration: generation)
            if model.accountGeneration == generation && model.errorMessage == nil { close() }
        }
    }
#endif

    private var originalTitle: String {
        snapshot?.title.flatMap { $0.isEmpty ? nil : $0 } ?? (snapshot?.kind == .tweet && item.title == nil ? "Post on X" : item.sourceTitle)
    }

    private var readerHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.summaryTitle ?? originalTitle)
                .accessibilityIdentifier("reader-title")
#if os(macOS)
                .font(.system(size: 27, weight: .regular))
#else
                .font(.title.weight(.bold))
#endif
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Text(snapshot?.byline.flatMap { $0.isEmpty ? nil : $0 } ?? item.domain)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button { model.open(item) } label: {
                Label("Open original", systemImage: "safari")
            }
            .buttonStyle(.bordered)
            .tint(Color("ReadingAccent"))
            .accessibilityIdentifier("open-original-button")
            .keyboardShortcut("o", modifiers: .command)
        }
    }

    private var readerDetails: some View {
        DisclosureGroup("Details") {
            VStack(alignment: .leading, spacing: 10) {
                LabeledContent("Source title", value: originalTitle)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("reader-source-title")
                Label(item.latestDate.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
                Text(item.url).textSelection(.enabled)
                if let publishedDate = snapshot?.publishedDate, !publishedDate.isEmpty {
                    Text("Published \(publishedDate)")
                }
                if let fetchedAt = snapshot?.fetchedAt {
                    Text("Saved copy fetched \(fetchedAt.formatted(date: .abbreviated, time: .shortened))")
                }
                if let message = reply?.fetch?.message, !message.isEmpty { Text(message) }
                CategoryAssignmentMenu(model: model, item: item)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.top, 8)
        }
    }

    @ViewBuilder private var contentSurface: some View {
        if !model.canMutate {
            Text("The reader is paused while your account is unavailable. Reconnect to continue.")
                .foregroundStyle(.secondary)
        } else if let snapshot {
            VStack(alignment: .leading, spacing: 10) {
                if model.downloads.storagePaused {
                    statusBanner("Downloads paused · storage unavailable", systemImage: "internaldrive", color: .orange)
                }
                if snapshot.kind == .tweet {
                    Label("Downloaded copy", systemImage: "arrow.down.circle.fill")
                        .font(.headline).accessibilityIdentifier("x-downloaded-copy")
                }
                if (snapshot.missingMedia ?? 0) > 0 {
                    statusBanner("Some media unavailable · Refresh to retry", systemImage: "photo.badge.exclamationmark", color: .orange)
                }
                if status == .queued {
                    statusBanner("Refresh queued", systemImage: "clock", color: .secondary)
                } else if status == .stale {
                    statusBanner("Saved copy · refresh failed", systemImage: "clock.arrow.circlepath", color: .orange)
                } else if status == .loading {
                    statusBanner("Refreshing saved copy…", systemImage: "arrow.clockwise", color: .secondary)
                }
                ArticleWebView(
                    html: ReaderHTML.bodyWithoutDuplicateHeading(snapshot.body, title: snapshot.title ?? item.sourceTitle),
                    baseURL: nil, height: $articleHeight,
                    fontSize: dynamicTypeSize.isAccessibilitySize ? 22 : 18
                )
                    .id(dynamicTypeSize)
                    .frame(height: max(snapshot.kind == .tweet ? 100 : 260, articleHeight))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .accessibilityIdentifier("article-content")
            }
        } else if model.downloads.storagePaused {
            contentFailure("Downloads paused · storage unavailable")
        } else {
            switch status {
            case .loading:
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Downloading a reading copy…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 260)
                .accessibilityIdentifier("content-loading")
            case .queued:
                contentFailure("Download queued")
            case nil, .removed, .cancelled:
                contentFailure(status == .removed ? "Download removed" : "No saved copy yet")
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
        return VStack(alignment: .leading, spacing: 12) {
            Label(message, systemImage: status == .failure || status == .unavailable ? "exclamationmark.triangle" : "arrow.down.circle")
                .font(.headline)
            Text(reply?.fetch?.message ?? "Choose Download now to save a copy, or open the original link.")
                .foregroundStyle(.secondary)
            Button { Task { await model.loadContent(for: item, download: true, expectedGeneration: model.accountGeneration) } } label: {
                Label("Download now", systemImage: "arrow.down.circle")
            }
            .buttonStyle(.borderedProminent)
            .tint(Color("ReadingAccent"))
            .accessibilityIdentifier("download-now-button")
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
    var endOnly = false
    var primaryOnly = false

    var body: some View {
        Group {
#if os(macOS)
            if endOnly {
                if item.state == .unread {
                    Button("Mark read", systemImage: "checkmark") { decide(.read) }
                        .accessibilityIdentifier("mark-read-at-end")
                        .disabled(model.isBusy || !model.canMutate)
                }
            } else if primaryOnly {
                primaryButton
            } else {
                HStack(spacing: 8) { decisionButtons; refreshButton }
            }
#else
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { decisionButtons }
                VStack(spacing: 8) { decisionButtons }
            }
#endif
        }
        .buttonStyle(.bordered)
#if os(macOS)
        .controlSize(endOnly ? .large : .regular)
#else
        .controlSize(.large)
#endif
    }
    @ViewBuilder private var decisionButtons: some View {
        primaryButton
        if item.state == .unread {
            Button { decide(.dismissed) } label: { Label("Dismiss", systemImage: "minus.circle").fixedSize() }
                .accessibilityIdentifier("dismiss-button")
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(model.isBusy || !model.canMutate)
        }
    }
    @ViewBuilder private var primaryButton: some View {
        if item.state == .unread {
            Button { decide(.read) } label: { Label("Mark read", systemImage: "checkmark").fixedSize() }
                .accessibilityIdentifier("mark-read-button")
                .keyboardShortcut("r", modifiers: [.command, .shift])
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
        }.accessibilityIdentifier("content-refresh-button")
            .disabled(!model.canMutate || model.isBusy ||
                      (model.contentURL == item.url && model.content?.fetch?.status == .loading)) }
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
    let fontSize: Int
    var body: some View { ArticleWebViewRepresentable(html: html, baseURL: baseURL, height: $height, fontSize: fontSize) }
}

#if os(iOS)
private struct ArticleWebViewRepresentable: UIViewRepresentable {
    let html: String; let baseURL: URL?; @Binding var height: CGFloat; let fontSize: Int
    func makeUIView(context: Context) -> WKWebView { makeWebView(context.coordinator) }
    func updateUIView(_ view: WKWebView, context: Context) { context.coordinator.height = $height; context.coordinator.loadIfNeeded(html: ReaderHTML.document(html, macFontSize: fontSize), baseURL: baseURL, in: view) }
    func makeCoordinator() -> Coordinator { Coordinator() }
    private func makeWebView(_ coordinator: Coordinator) -> WKWebView {
        let config = WKWebViewConfiguration(); config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: config); view.navigationDelegate = coordinator; view.scrollView.isScrollEnabled = false
        view.isOpaque = false; view.backgroundColor = .clear; return view
    }
    final class Coordinator: NSObject, WKNavigationDelegate {
        var loadedHTML: String?
        var expectedBaseURL: URL?
        var height: Binding<CGFloat>?
        func loadIfNeeded(html: String, baseURL: URL?, in view: WKWebView) { if loadedHTML != html { loadedHTML = html; expectedBaseURL = baseURL; view.loadHTMLString(html, baseURL: baseURL) } }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { webView.evaluateJavaScript("Math.ceil(document.body.getBoundingClientRect().height)") { [weak self] value, _ in if let height = value as? Double { self?.height?.wrappedValue = CGFloat(height) } } }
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
    let html: String; let baseURL: URL?; @Binding var height: CGFloat; let fontSize: Int
    func makeNSView(context: Context) -> WKWebView { makeWebView(context.coordinator) }
    func updateNSView(_ view: WKWebView, context: Context) { context.coordinator.height = $height; context.coordinator.loadIfNeeded(html: ReaderHTML.document(html, macFontSize: fontSize), baseURL: baseURL, in: view) }
    func makeCoordinator() -> Coordinator { Coordinator() }
    private func makeWebView(_ coordinator: Coordinator) -> WKWebView { let config = WKWebViewConfiguration(); config.websiteDataStore = .nonPersistent(); config.defaultWebpagePreferences.allowsContentJavaScript = false; let view = ReadingWebView(frame: .zero, configuration: config); view.navigationDelegate = coordinator; view.setValue(false, forKey: "drawsBackground"); return view }
    final class Coordinator: NSObject, WKNavigationDelegate {
        var loadedHTML: String?
        var expectedBaseURL: URL?
        var height: Binding<CGFloat>?
        func loadIfNeeded(html: String, baseURL: URL?, in view: WKWebView) { if loadedHTML != html { loadedHTML = html; expectedBaseURL = baseURL; view.loadHTMLString(html, baseURL: baseURL) } }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { webView.evaluateJavaScript("Math.ceil(document.body.getBoundingClientRect().height)") { [weak self] value, _ in if let height = value as? Double { self?.height?.wrappedValue = CGFloat(height) } } }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) { if action.navigationType == .linkActivated, let url = action.request.url, ["http", "https"].contains(url.scheme?.lowercased()) { NSWorkspace.shared.open(url); decisionHandler(.cancel) } else { decisionHandler((action.navigationType == .other && (action.request.url?.absoluteString == "about:blank" || action.request.url == expectedBaseURL)) ? .allow : .cancel) } }
    }
}
#endif

#if os(macOS)
/// The outer SwiftUI reader owns scrolling. Retain its actual offset per item
/// while the window is open, including positions within a long HTML body.
struct ReaderScrollOffset: NSViewRepresentable {
    let position: Binding<CGFloat>

    func makeNSView(context: Context) -> NSView { NSView(frame: .zero) }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.position = position
        let coordinator = context.coordinator
        DispatchQueue.main.async {
            coordinator.attach(to: view)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(position: position) }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.invalidate()
    }

    final class Coordinator {
        var position: Binding<CGFloat>
        private weak var scrollView: NSScrollView?
        private var scrollObserver: NSObjectProtocol?
        private var sizeObserver: NSObjectProtocol?
        private var needsRestore = true
        private var active = true

        init(position: Binding<CGFloat>) { self.position = position }

        func attach(to view: NSView) {
            guard active else { return }
            var parent: NSView? = view
            while let current = parent, !(current is NSScrollView) { parent = current.superview }
            guard let scroll = parent as? NSScrollView else { return }
            if scrollView !== scroll {
                detach()
                scrollView = scroll
                needsRestore = true
                scroll.contentView.postsBoundsChangedNotifications = true
                scrollObserver = NotificationCenter.default.addObserver(
                    forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main
                ) { [weak self] _ in self?.recordScroll() }
                if let document = scroll.documentView {
                    document.postsFrameChangedNotifications = true
                    sizeObserver = NotificationCenter.default.addObserver(
                        forName: NSView.frameDidChangeNotification, object: document, queue: .main
                    ) { [weak self] _ in self?.restoreIfPossible() }
                }
            }
            restoreIfPossible()
        }

        private func restoreIfPossible() {
            guard needsRestore, let scrollView else { return }
            let target = max(0, position.wrappedValue)
            let maxOffset = max(0, (scrollView.documentView?.bounds.height ?? 0) - scrollView.contentView.bounds.height)
            guard target == 0 || maxOffset >= target - 2 else { return }
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(target, maxOffset)))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            needsRestore = false
        }

        private func recordScroll() {
            guard !needsRestore, let scrollView else { return }
            let offset = max(0, scrollView.contentView.bounds.origin.y)
            if abs(position.wrappedValue - offset) > 0.5 { position.wrappedValue = offset }
        }

        func detach() {
            if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
            if let sizeObserver { NotificationCenter.default.removeObserver(sizeObserver) }
            scrollObserver = nil; sizeObserver = nil; scrollView = nil
        }

        func invalidate() {
            active = false
            detach()
        }
    }
}
#endif

private enum ReaderHTML {
    /// Only remove a plain, leading heading that exactly repeats the reader title.
    /// Nested markup or any intervening content remains untouched.
    static func bodyWithoutDuplicateHeading(_ body: String, title: String) -> String {
        guard let pattern = try? NSRegularExpression(pattern: #"^\s*<h([12])(?:\s[^>]*)?>([^<>]*)</h\1>\s*"#, options: .caseInsensitive),
              let match = pattern.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
              let headingRange = Range(match.range(at: 2), in: body),
              body[headingRange].trimmingCharacters(in: .whitespacesAndNewlines) == title.trimmingCharacters(in: .whitespacesAndNewlines),
              let fullRange = Range(match.range, in: body) else { return body }
        var result = body
        result.removeSubrange(fullRange)
        return result
    }

    static func document(_ body: String, macFontSize: Int) -> String {
#if os(macOS)
        let bodyStyle = "font: \(macFontSize)px -apple-system, BlinkMacSystemFont, sans-serif; line-height: 1.6; max-width: 72ch; margin: 0 auto; padding: 4px; overflow-wrap: anywhere;"
#else
        let bodyStyle = "font: -apple-system-body; line-height: 1.55; margin: 0; padding: 4px; overflow-wrap: anywhere;"
#endif
        return """
        <!doctype html><html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src 'none'; connect-src 'none'; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'">
        <style>:root { color-scheme: light dark; } body { \(bodyStyle) } img { max-width: 100%; height: auto; border-radius: 10px; } a { color: #16834b; } h1,h2,h3 { line-height: 1.2; } pre { white-space: pre-wrap; }</style>
        </head><body>\(body)</body></html>
        """
    }
}
