#if os(macOS)
import SwiftUI
import AppKit

/// A disclosure button and sibling actions: starting a drag or pressing an
/// action never activates the row's disclosure or enters the reader.
struct MacQuietRow: View {
    @Bindable var model: LibraryModel
    let item: LibraryItem
    let expanded: Bool
    let focused: FocusState<String?>.Binding
    let toggle: () -> Void
    let read: () -> Void
    let decided: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: item.isText ? "text.bubble" : "book.closed")
                        .foregroundStyle(.secondary).frame(width: 20)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.displayTitle).font(.body.weight(.medium)).lineLimit(2)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            Text(item.domain).lineLimit(1)
                            if item.state != .unread {
                                Text("·")
                                Label(item.state == .read ? "Read" : "Dismissed",
                                      systemImage: item.state == .read ? "checkmark" : "minus.circle")
                            }
                            if item.summaryUnavailable == true { Text("· Summary unavailable") }
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(QuietRowPressStyle())
            .focusable()
            .focused(focused, equals: item.id)
            .onKeyPress(keys: [.return, .space]) { _ in toggle(); return .handled }
            .accessibilityIdentifier("library-row-\(item.id)")
            .accessibilityLabel("\(item.displayTitle), \(item.domain)")
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .accessibilityAddTraits(expanded ? .isSelected : [])
            .accessibilityHint(expanded ? "Collapse preview" : "Expand preview")
            .onDrag {
                guard !item.isText, model.canMutate, !model.isBusy else { return NSItemProvider() }
                model.beginCategoryDrag()
                let payload = CategoryDragPayload(session: model.dragSessionID,
                    generation: model.accountGeneration, itemID: item.id)
                let data = (try? JSONEncoder().encode(payload)) ?? Data()
                let provider = NSItemProvider()
                provider.registerDataRepresentation(forTypeIdentifier: CategoryDragPayload.type,
                    visibility: .ownProcess) { completion in completion(data, nil); return nil }
                return provider
            } preview: {
                Label(item.displayTitle, systemImage: "book.closed")
                    .lineLimit(1).padding(8).frame(maxWidth: 260)
            }
            if expanded {
                MacInlinePreview(model: model, item: item, read: read, decided: decided)
                    .padding(.leading, 46).padding(.trailing, 14).padding(.bottom, 14)
            }
        }
        .background(expanded ? Color(nsColor: .controlBackgroundColor) : .clear,
                    in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(expanded ? (contrast == .increased ? 0.65 : 0.12) : 0), lineWidth: 1)
        }
        .shadow(color: .black.opacity(expanded && scheme == .light ? 0.05 : 0), radius: 5, y: 2)
    }
}

private struct QuietRowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(Color.primary.opacity(configuration.isPressed ? 0.06 : 0),
                                        in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct MacInlinePreview: View {
    @Bindable var model: LibraryModel
    let item: LibraryItem
    let read: () -> Void
    let decided: () -> Void
    private var reply: ContentReply? { model.contentURL == item.url ? model.content : nil }

    var body: some View {
        let generation = model.accountGeneration
        VStack(alignment: .leading, spacing: 12) {
            if item.isText {
                Text(item.textBody ?? "").lineLimit(4)
                Text("Saved on this device · text sync is off").font(.caption).foregroundStyle(.secondary)
            } else {
                if let snapshot = reply?.snapshot {
                    // Render only text from the sanitized saved snapshot; do
                    // not instantiate HTML, attachments, or a network surface.
                    if !excerpt(snapshot).isEmpty {
                        Text(excerpt(snapshot)).lineLimit(4)
                            .accessibilityIdentifier("inline-excerpt")
                    }
                    if let title = snapshot.title, title != item.displayTitle {
                        Text("Source: \(title)").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                } else if item.sourceTitle != item.displayTitle {
                    Text("Source: \(item.sourceTitle)").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Text(contentStatus).font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("inline-content-status")
                CategoryAssignmentMenu(model: model, item: item)
                let assigned = Set(model.assignments.filter { $0.url == item.url }.map(\.categoryID))
                let names = model.categories.filter { assigned.contains($0.id) }.map(\.name)
                if !names.isEmpty {
                    Text(names.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actions(generation: generation) }
                VStack(alignment: .leading, spacing: 8) { actions(generation: generation) }
            }
            .buttonStyle(.bordered)
        }
        .font(.callout)
        .task(id: item.id + "\u{0}" + String(generation)) {
            if !item.isText { await model.loadContent(for: item, expectedGeneration: generation) }
        }
    }

    private func excerpt(_ snapshot: ContentSnapshot) -> String {
        guard !snapshot.extractorVersion.hasPrefix("x-official-embed-reference") else { return "" }
        var text = snapshot.body.replacingOccurrences(of: #"<[^>]*>"#, with: " ", options: .regularExpression)
        for (entity, value) in [("&nbsp;", " "), ("&quot;", "\""), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: value)
        }
        return String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(600))
    }

    private var contentStatus: String {
        if reply?.snapshot != nil {
            if reply?.fetch?.status == .stale || reply?.fetch?.status == .failure { return "Saved copy available · refresh failed" }
            if (reply?.snapshot?.missingMedia ?? 0) > 0 { return "Saved copy · some media unavailable" }
            if reply?.fetch?.status == .loading { return "Saved copy available · refreshing" }
            return "Saved copy available offline"
        }
        guard let reply else { return "Checking saved content…" }
        switch reply.fetch?.status {
        case .queued: return "Download queued"
        case .loading: return "Downloading saved content…"
        case .removed: return "Download removed · open reader to download again"
        case .failure: return "Download failed · open reader to retry"
        case .unavailable: return "Saved content unavailable · open reader for details"
        case .cancelled: return "Download cancelled · open reader to retry"
        default: return "No saved copy · open reader to download"
        }
    }

    @ViewBuilder private func actions(generation: UInt64) -> some View {
        Button(item.isText ? "Read text" : "Read article", systemImage: "book", action: read)
            .accessibilityIdentifier("read-item")
        if item.state == .unread {
            Button("Mark read", systemImage: "checkmark") { decide(.read, generation: generation) }
                .accessibilityIdentifier("mark-read-button")
                .disabled(model.isBusy || !model.canMutate)
            Button("Dismiss", systemImage: "minus.circle") { decide(.dismissed, generation: generation) }
                .accessibilityIdentifier("dismiss-button")
                .disabled(model.isBusy || !model.canMutate)
        } else {
            Button("Restore", systemImage: "arrow.uturn.backward") { decide(.unread, generation: generation) }
                .accessibilityIdentifier("restore-button")
                .disabled(model.isBusy || !model.canMutate)
        }
    }

    private func decide(_ state: ReadingState, generation: UInt64) {
        Task {
            await model.decide(item, state: state, expectedGeneration: generation)
            if model.accountGeneration == generation && model.errorMessage == nil { decided() }
        }
    }
}

struct MacQuickFind: View {
    @Bindable var model: LibraryModel
    let choose: (LibraryItem) -> Void
    let filter: (String) -> Void
    @State private var query: String
    @State private var selectedID: String?
    @FocusState private var searchFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(model: LibraryModel, initialQuery: String, choose: @escaping (LibraryItem) -> Void,
         filter: @escaping (String) -> Void) {
        self.model = model; self.choose = choose; self.filter = filter
        _query = State(initialValue: initialQuery)
    }

    private var results: [LibraryItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        let categories = Set(model.categories.filter { $0.name.localizedCaseInsensitiveContains(needle) }.map(\.id))
        let urls = Set(model.assignments.filter { categories.contains($0.categoryID) }.map(\.url))
        return model.items.filter {
            $0.displayTitle.localizedCaseInsensitiveContains(needle) ||
            (!$0.isText && ($0.url.localizedCaseInsensitiveContains(needle) ||
                $0.domain.localizedCaseInsensitiveContains(needle) || urls.contains($0.url)))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Quick Find").font(.title2.weight(.semibold))
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            TextField("Title, URL, domain, or category", text: $query)
                .textFieldStyle(.roundedBorder).focused($searchFocused)
                .accessibilityIdentifier("quick-find-query")
                .onSubmit { if let item = results.first(where: { $0.id == selectedID }) { choose(item) } }
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onKeyPress(.upArrow) { move(-1); return .handled }
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView("Find something saved", systemImage: "magnifyingglass",
                    description: Text("Search unread links, texts on this Mac, and History."))
            } else if results.isEmpty {
                ContentUnavailableView("No matches", systemImage: "magnifyingglass",
                    description: Text("Try a different title, URL, domain, or category."))
            } else {
                ScrollViewReader { proxy in
                    List(results, selection: $selectedID) { item in
                        Button { choose(item) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.displayTitle).lineLimit(2)
                                Text("\(item.isText ? "Text · on this Mac" : "Link · " + item.domain) · \(item.state == .unread ? (item.isText ? "Unread Texts" : "Unread Links") : "History · " + (item.state == .read ? "Read" : "Dismissed"))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).tag(item.id).id(item.id)
                        .accessibilityIdentifier("quick-find-result-\(item.id)")
                    }
                    .onChange(of: selectedID) { _, id in if let id { proxy.scrollTo(id) } }
                }
            }
            Button("Filter current list") { filter(query) }
                .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("quick-find-filter")
        }
        .padding(20).frame(width: 520, height: 400)
        .onAppear { searchFocused = true; selectedID = results.first?.id }
        .onChange(of: results.map(\.id)) { _, ids in
            if selectedID == nil || !ids.contains(selectedID!) { selectedID = ids.first }
        }
    }

    private func move(_ step: Int) {
        let items = results
        let index = items.firstIndex { $0.id == selectedID } ?? (step > 0 ? -1 : items.count)
        let next = min(max(index + step, 0), items.count - 1)
        if items.indices.contains(next) { selectedID = items[next].id }
    }
}
#endif
