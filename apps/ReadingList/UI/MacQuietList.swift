#if os(macOS)
import SwiftUI
import AppKit

/// One click selects the article. Selection persists while focus moves to the reader.
struct MacQuietRow: View {
    @Bindable var model: LibraryModel
    let item: LibraryItem
    let selected: Bool
    let focused: FocusState<String?>.Binding
    let select: () -> Void
    let read: () -> Void
    let move: (Int) -> Void
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Button(action: select) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: item.isText ? "text.bubble" : "book.closed")
                    .foregroundStyle(.secondary).frame(width: 18)
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.displayTitle)
                        .font(.system(size: 15, weight: selected ? .medium : .regular))
                        .lineLimit(2).multilineTextAlignment(.leading)
                    HStack(spacing: 5) {
                        Text(item.domain).lineLimit(1)
                        if item.state != .unread {
                            Text("·")
                            Text(item.state == .read ? "Read" : "Dismissed")
                        }
                        Spacer(minLength: 8)
                        Text(item.latestDate, format: .dateTime.month(.abbreviated).day().hour().minute())
                            .font(.system(size: 11))
                            .fixedSize()
                            .help(item.latestDate.formatted(date: .complete, time: .shortened))
                            .accessibilityIdentifier("library-timestamp-\(item.id)")
                    }.font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable()
        .focusEffectDisabled()
        .focused(focused, equals: item.id)
        .onKeyPress(.return) { read(); return .handled }
        .onKeyPress(.downArrow) { move(1); return .handled }
        .onKeyPress(.upArrow) { move(-1); return .handled }
        .accessibilityIdentifier("library-row-\(item.id)")
        .accessibilityLabel("\(item.displayTitle), \(item.domain), \(item.latestDate.formatted(date: .abbreviated, time: .shortened))")
        .accessibilityValue(selected ? "Selected" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("Show in reader. Press Return to focus the reader.")
        .background(selected ? Color.accentColor.opacity(contrast == .increased ? 0.24 : 0.13) : .clear,
                    in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(focused.wrappedValue == item.id ? Color.accentColor : .clear,
                              lineWidth: contrast == .increased ? 2 : 1.5)
        }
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
