import SwiftUI
import Observation

/// Native Library presentation for both LaterMac and LaterPhone.
/// LibraryModel sends commands to the platform's single store/sync owner.
struct LibraryRootView: View {
    @Bindable private var model: LibraryModel
    @State private var tab: LibraryTab = .unreadLinks
    @State private var query = ""
    @State private var selectedID: String?
    @State private var showingSetup = false
    @State private var creatingText: Bool?
    @State private var showingCategoryManager = false
    @State private var categoryFilter: CategoryFilter = .all
    @State private var showingImportConfirmation = false
    @State private var showingRemoveAllConfirmation = false
#if os(macOS)
    @State private var showingDownloads = false
    @State private var showingCollection = false
#endif
#if os(iOS)
    @State private var showingStatusDetails = false
#endif

    init(model: LibraryModel) { _model = Bindable(model) }

    private var filteredItems: [LibraryItem] {
        let wanted: Set<ReadingState> = tab.isUnread ? [.unread] : [.read, .dismissed]
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let includedCategoryIDs: Set<String>
        if case .category(let id) = categoryFilter {
            includedCategoryIDs = CategoryProjection.descendantIDs(of: id, in: model.categories)
        } else { includedCategoryIDs = [] }
        return model.items.filter { item in
            let categoryMatch: Bool = {
                switch categoryFilter {
                case .all: return true
                case .uncategorized: return !item.isText && !model.assignments.contains { $0.url == item.url }
                case .category:
                    return model.assignments.contains { $0.url == item.url && includedCategoryIDs.contains($0.categoryID) }
                }
            }()
            let kindMatch = tab == .history || (tab == .unreadTexts ? item.isText : !item.isText)
            return wanted.contains(item.state) && kindMatch && categoryMatch && (needle.isEmpty ||
                item.displayTitle.lowercased().contains(needle) ||
                item.url.lowercased().contains(needle) ||
                item.domain.lowercased().contains(needle))
        }
    }

    public var body: some View {
        Group {
#if os(macOS)
            VStack(spacing: 0) {
                macLayout.frame(maxHeight: .infinity)
                Divider()
                MacLibraryStatus(model: model, showingDownloads: $showingDownloads,
                    showingCollection: $showingCollection,
                    setup: { showingSetup = true }, importMonth: { showingImportConfirmation = true },
                    removeDownloads: { showingRemoveAllConfirmation = true })
            }
#else
            phoneLayout
#endif
        }
        .task { await model.refresh() }
        .confirmationDialog("Remove all saved downloads from this device?", isPresented: $showingRemoveAllConfirmation) {
            Button("Remove all downloads", role: .destructive) { Task { await model.downloadAction("removeAllDownloads") } }
        } message: { Text("Library links and reading history will stay here.") }
        .sheet(isPresented: Binding(get: { creatingText != nil }, set: { if !$0 { creatingText = nil } })) {
            if let isText = creatingText {
                CreateItemSheet(model: model, isText: isText) { id in
                    tab = isText ? .unreadTexts : .unreadLinks
                    categoryFilter = .all; query = ""
#if os(macOS)
                    selectedID = id
#else
                    selectedID = nil
#endif
                }
            }
        }
        .sheet(isPresented: $showingSetup) { setupSheet }
        .sheet(isPresented: $showingCategoryManager) { CategoryManagerView(model: model) }
        .alert("Import previous month?", isPresented: $showingImportConfirmation) {
            Button("Import") { Task { await model.importPreviousMonth() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Older links keep their original dates and decisions.") }
        .onChange(of: tab) { _, tab in
            if tab == .unreadTexts { categoryFilter = .all }
#if os(macOS)
            selectedID = filteredItems.first?.id
#else
            selectedID = nil
#endif
        }
        .onChange(of: selectedID) { _, id in if id == nil { model.clearContent() } }
        .onChange(of: model.accountGeneration) { _, _ in
            creatingText = nil
            showingCategoryManager = false; showingSetup = false; showingImportConfirmation = false; categoryFilter = .all
#if os(macOS)
            model.endCategoryDrag()
            showingDownloads = false; showingCollection = false
            selectedID = filteredItems.first?.id
#else
            selectedID = nil
#endif
        }
        .onChange(of: model.categories.map(\.id)) { _, ids in
            if case .category(let id) = categoryFilter, !ids.contains(id) { categoryFilter = .all }
        }
#if os(macOS)
        .safeAreaInset(edge: .bottom) { undoBar }
#endif
    }

    #if os(macOS)
    private var macLayout: some View {
        NavigationSplitView {
            List(selection: Binding<LibraryTab?>(
                get: { tab }, set: { if let selection = $0 { tab = selection } }
            )) {
                NavigationLink(value: LibraryTab.unreadLinks) {
                    Label("Unread Links", systemImage: "tray.full")
                        .badge(model.items.filter { !$0.isText && $0.state == .unread }.count)
                }.accessibilityIdentifier("nav-unread-links")
                NavigationLink(value: LibraryTab.unreadTexts) {
                    Label("Unread Texts", systemImage: "text.bubble")
                        .badge(model.items.filter { $0.isText && $0.state == .unread }.count)
                }.accessibilityIdentifier("nav-unread-texts")
                NavigationLink(value: LibraryTab.history) {
                    Label("History", systemImage: "clock.arrow.circlepath")
                }.accessibilityIdentifier("nav-history")
                Section("Categories") {
                    categorySidebarRow("All items", systemImage: "square.stack", filter: .all)
                    categorySidebarRow("Uncategorized", systemImage: "tag.slash", filter: .uncategorized)
                    CategorySidebarTree(categories: model.categories, parentID: nil) { category, expand in
                        categorySidebarRow(category.name, systemImage: "tag", filter: .category(category.id), color: category.color, expand: expand)
                            .modifier(CategoryDropTarget(model: model, category: category))
                    }
                    Button { showingCategoryManager = true } label: {
                        Label("Manage categories", systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sidebar-manage-categories")
                }
            }
            .springLoadingBehavior(.disabled)
            .navigationTitle("Library")
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 270)
        } content: {
            itemList
                .frame(minWidth: 320)
                .navigationSplitViewColumnWidth(min: 320, ideal: 370, max: 480)
                .navigationTitle(tab.title)
                .searchable(text: $query, placement: .sidebar, prompt: tab.searchPrompt)
        } detail: {
            if let item = selectedItem {
                detail(item)
                    .id(item.url + "\u{0}" + item.occurrenceID)
            } else {
                ContentUnavailableView("Select an item", systemImage: "book.closed", description: Text("Choose an item to see its details."))
            }
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { createButton }
            ToolbarItem(placement: .primaryAction) {
                Button("Collect", systemImage: "arrow.clockwise") { Task { await model.collectNow() } }
                    .labelStyle(.titleAndIcon)
                    .disabled(model.isBusy || !model.canMutate)
                    .accessibilityIdentifier("collect-now")
            }
            ToolbarItem(placement: .automatic) {
                Menu {
                    Section("Collection") {
                        Button("Collection setup…", systemImage: "person.crop.circle.badge.plus") { showingSetup = true }
                        Button("Import previous month…", systemImage: "calendar.badge.plus") { showingImportConfirmation = true }
                            .disabled(model.isBusy || !model.canMutate)
                            .accessibilityIdentifier("import-previous-month")
                    }
                    Section("Status") {
                        Button("Downloads…", systemImage: "arrow.down.circle") { showingCollection = false; showingDownloads = true }
                        Button("Collection…", systemImage: "arrow.clockwise") { showingDownloads = false; showingCollection = true }
                    }
                } label: { Label("Library actions", systemImage: "ellipsis.circle") }
                .accessibilityIdentifier("library-actions")
            }
        }
        .task { selectedID = selectedID ?? filteredItems.first?.id }
        .onChange(of: filteredItems.map(\.id)) { _, ids in
            if selectedID == nil || !ids.contains(selectedID!) { self.selectedID = ids.first }
        }
    }

    private func categorySidebarRow(_ title: String, systemImage: String, filter: CategoryFilter, color: String? = nil, expand: (() -> Void)? = nil) -> some View {
        Button {
            if model.categoryDragActive && NSEvent.pressedMouseButtons != 0 { expand?(); return }
            if tab == .unreadTexts { tab = .unreadLinks }
            categoryFilter = filter
        } label: {
            HStack {
                Label {
                    Text(title)
                } icon: {
                    if case .category = filter { CategorySwatch(color: color) }
                    else { Image(systemName: systemImage) }
                }
                Spacer(minLength: 4)
                if tab != .unreadTexts && categoryFilter == filter {
                    Image(systemName: "checkmark").foregroundStyle(Color("ReadingAccent"))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .springLoadingBehavior(expand == nil ? .disabled : .enabled)
        .accessibilityAddTraits(tab != .unreadTexts && categoryFilter == filter ? .isSelected : [])
        .accessibilityIdentifier("sidebar-category-\(title)")
    }

    #endif
    private var phoneLayout: some View {
#if os(iOS)
        NavigationStack {
            VStack(spacing: 0) {
                phoneStatus
                phoneDestinations
                undoBar
                itemList
            }
                .navigationTitle("Library")
                .searchable(text: $query, prompt: tab.searchPrompt)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { createButton }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            setupActions
                            Divider()
                            Button("Manage categories", systemImage: "tag") { showingCategoryManager = true }
                                .accessibilityIdentifier("manage-categories-button")
                        } label: { Image(systemName: "ellipsis.circle") }
                            .accessibilityLabel("Library actions")
                    }
                }
                .sheet(item: selectedBinding) { item in
                    NavigationStack { detail(item) }
                        .presentationDetents([.large])
                }
        }
#else
        EmptyView()
#endif
    }

    private var itemList: some View {
        VStack(alignment: .leading, spacing: 0) {
#if os(iOS)
            if tab != .unreadTexts {
                CategoryFilterPicker(selection: $categoryFilter, categories: model.categories)
                    .padding(.horizontal, 12).padding(.vertical, 6)
            }
#endif
            Group {
                if filteredItems.isEmpty {
                    emptyState
                } else {
                    List(selection: $selectedID) {
                        if tab.isUnread {
                            Section(tab.title) {
                                itemRows(filteredItems)
                                if tab == .unreadTexts {
                                    Text(model.isDemo ? "Synthetic texts · saved on this device" : "Texts stay on the device where they were created or imported. Text sync is off.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        } else { itemRows(filteredItems) }
                    }
                    .listStyle(.plain)
                    .id(tab)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .refreshable { await model.refresh() }
    }

    private func itemRows(_ items: [LibraryItem]) -> some View {
        ForEach(items) { item in
            LibraryRow(item: item, tab: tab, isSelected: selectedID == item.id) { select(item) }
                .tag(item.id)
#if os(macOS)
                .onDrag {
                    guard !item.isText, model.canMutate, !model.isBusy else { return NSItemProvider() }
                    model.beginCategoryDrag()
                    let payload = CategoryDragPayload(session: model.dragSessionID, generation: model.accountGeneration, itemID: item.id)
                    let data = (try? JSONEncoder().encode(payload)) ?? Data()
                    let provider = NSItemProvider()
                    provider.registerDataRepresentation(forTypeIdentifier: CategoryDragPayload.type, visibility: .ownProcess) { completion in
                        completion(data, nil)
                        return nil
                    }
                    return provider
                } preview: {
                    Label(item.displayTitle, systemImage: "book.closed")
                        .lineLimit(1).padding(8).frame(maxWidth: 260)
                }
#endif
                .accessibilityIdentifier("library-row-\(item.id)")
        }
    }

    @ViewBuilder private func detail(_ item: LibraryItem) -> some View {
        let generation = model.accountGeneration
        if item.isText {
            TextContentPane(model: model, item: item) {
                if generation == model.accountGeneration { selectedID = nil }
            }
        } else {
            ReaderContentPane(model: model, item: item) {
                if generation == model.accountGeneration { selectedID = nil }
            }
        }
    }

    private var selectedItem: LibraryItem? { filteredItems.first { $0.id == selectedID } }
    private var selectedBinding: Binding<LibraryItem?> { Binding(get: { selectedItem }, set: { selectedID = $0?.id }) }
    private func select(_ item: LibraryItem) { selectedID = item.id }
#if os(iOS)
    private var phoneDestinations: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                ForEach(LibraryTab.allCases) { destination in
                    Button { tab = destination } label: {
                        Text(destination.shortTitle)
                            .font(.subheadline.weight(tab == destination ? .semibold : .regular))
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(tab == destination ? Color("ReadingAccent") : .secondary)
                    .background(tab == destination ? Color("ReadingAccent").opacity(0.12) : .clear,
                                in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityAddTraits(tab == destination ? .isSelected : [])
                    .accessibilityIdentifier("nav-phone-\(destination.rawValue)")
                }
            }
            Picker("View", selection: $tab) {
                ForEach(LibraryTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("tab-picker")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
    }
#endif
    private var downloadControls: some View {
        let summary = model.downloads
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Label("\(ByteCountFormatter.string(fromByteCount: summary.bytes, countStyle: .file)) saved · \(summary.saved) links", systemImage: "internaldrive")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("download-storage")
                Button("Remove all downloads", role: .destructive) { showingRemoveAllConfirmation = true }
                    .font(.caption)
                    .disabled(summary.saved == 0 || !model.canMutate)
                    .accessibilityIdentifier("remove-all-downloads-button")
                Spacer(minLength: 0)
                if summary.unmetered {
                    Button("Download all now") { Task { await model.downloadAction("downloadAll") } }
                        .accessibilityIdentifier("download-all-button")
                } else {
                    Menu {
                        Button("Wait for Wi-Fi") { Task { await model.downloadAction("downloadAll") } }
                        Button("Download using cellular") { Task { await model.downloadAction("downloadAll", allowsCellular: true) } }
                            .accessibilityIdentifier("download-cellular-button")
                    } label: { Text("Download all now") }
                        .accessibilityIdentifier("download-all-button")
                }
            }
            .buttonStyle(.borderless)
            if summary.batchTotal > 0 {
                HStack(spacing: 8) {
                    ProgressView(value: Double(summary.batchCompleted), total: Double(summary.batchTotal))
                        .frame(maxWidth: 150)
                    Text("\(summary.batchCompleted) of \(summary.batchTotal) saved").font(.caption)
                    if summary.batchCancelled {
                        Text("Cancelled").font(.caption).foregroundStyle(.secondary)
                    }
                    if summary.queued > 0 && !summary.batchCancelled {
                        Button("Cancel") { Task { await model.downloadAction("cancelDownloads") } }
                            .accessibilityIdentifier("cancel-downloads-button")
                    }
                }
                .accessibilityElement(children: .contain)
            }
            if summary.failed > 0 || summary.storagePaused {
                HStack(spacing: 8) {
                    if summary.storagePaused { Text("Downloads paused · storage unavailable").font(.caption).foregroundStyle(.orange) }
                    if summary.failed > 0 {
                        Button("Retry failed (\(summary.failed))") { Task { await model.downloadAction("retryFailed") } }
                            .font(.caption)
                            .accessibilityIdentifier("retry-failed-button")
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("download-controls")
    }

    private var phoneStatus: some View {
#if os(iOS)
        VStack(alignment: .leading, spacing: 6) {
            downloadControls
            Button { showingStatusDetails.toggle() } label: {
                HStack(spacing: 7) {
                    Image(systemName: model.errorMessage == nil ? "checkmark.circle" : "exclamationmark.triangle")
                    Text(model.syncStatus).lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: showingStatusDetails ? "chevron.up" : "chevron.down").font(.caption)
                }
                .font(.caption)
                .foregroundStyle(model.errorMessage == nil ? Color.secondary : Color.red)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("status-details-toggle")
            if showingStatusDetails {
                Text(model.collectionStatus).font(.caption).foregroundStyle(.secondary)
                if model.isDemo { Text("Demo data · no personal Messages or cloud access").font(.caption2).foregroundStyle(.secondary) }
            }
            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("error-status")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.vertical, 8)
        .background(.thinMaterial)
#else
        EmptyView()
#endif
    }
    @ViewBuilder private var createButton: some View {
        if tab.isUnread {
            Button { creatingText = tab == .unreadTexts } label: {
                Label("Create New", systemImage: "plus")
            }
            .accessibilityLabel(tab == .unreadTexts ? "Create new text" : "Create new link")
            .accessibilityIdentifier("create-new-item")
            .disabled(!model.canMutate || model.isBusy)
        }
    }
    @ViewBuilder private var setupActions: some View {
        Button("Set up collection", systemImage: "person.crop.circle.badge.plus") { showingSetup = true }
#if os(macOS)
        Button("Import previous month", systemImage: "calendar.badge.plus") { showingImportConfirmation = true }.accessibilityIdentifier("import-previous-month").disabled(model.isBusy || !model.canMutate)
        Button("Collect now", systemImage: "arrow.clockwise") { Task { await model.collectNow() } }.accessibilityIdentifier("collect-now").disabled(model.isBusy || !model.canMutate)
#endif
    }
    private var undoBar: some View {
        let generation = model.accountGeneration
        return Group {
            if model.hasUndo {
                HStack(spacing: 10) {
                    Text(model.undoMessage ?? "Action completed")
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(model.undoTitle) { Task { await model.undo(expectedGeneration: generation) } }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("undo-button")
                        .keyboardShortcut("z", modifiers: .command)
                        .disabled(model.isBusy || !model.canMutate)
                    Button { model.clearUndo() } label: {
                        Image(systemName: "xmark").frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss undo")
                }
                .padding(.leading, 16)
                .padding(.trailing, 4)
                .padding(.vertical, 4)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            let hasQuery = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let hasCategory = categoryFilter != .all && tab != .unreadTexts
            ContentUnavailableView(
                hasQuery ? "No matches" : (hasCategory ? "No links in this category" : tab.emptyTitle),
                systemImage: hasQuery ? "magnifyingglass" : (hasCategory ? "tag" : tab.emptySymbol),
                description: Text(hasQuery ? "Try a different title, URL, or domain." :
                    (hasCategory ? "This category has no items in the current view." : tab.emptyMessage))
            )
            if hasQuery {
                Button("Clear search") { query = "" }.accessibilityIdentifier("clear-search-button")
            } else if hasCategory {
                Button("Show all") { categoryFilter = .all }.accessibilityIdentifier("show-all-button")
            } else if tab.isUnread {
                Button(tab == .unreadTexts ? "New text" : "New link") {
                    creatingText = tab == .unreadTexts
                }
                .disabled(!model.canMutate || model.isBusy)
                .accessibilityIdentifier("empty-create-button")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("empty-state")
    }
    @ViewBuilder private var setupSheet: some View {
#if os(macOS)
        CollectionSetupView(model: model)
#else
        NavigationStack {
            Form {
                Text("The owning Mac reads Messages locally. This phone can read and decide on links, but does not access Messages.")
                    .foregroundStyle(.secondary)
                Text("Collection setup is completed on the owning Mac.")
                    .foregroundStyle(.secondary)
            }
            .navigationTitle("Collection setup")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { showingSetup = false } } }
        }
#endif
    }
}

private enum LibraryTab: String, CaseIterable, Identifiable {
    case unreadLinks, unreadTexts, history
    var id: String { rawValue }
    var isUnread: Bool { self != .history }
    var shortTitle: String {
        switch self { case .unreadLinks: "Links"; case .unreadTexts: "Texts"; case .history: "History" }
    }
    var searchPrompt: LocalizedStringResource {
        switch self { case .unreadLinks: "Search unread links"; case .unreadTexts: "Search unread texts"; case .history: "Search history" }
    }
    var emptySymbol: String { self == .history ? "clock.arrow.circlepath" : (self == .unreadTexts ? "text.bubble" : "tray") }
    var title: String {
        switch self {
        case .unreadLinks: "Unread Links"
        case .unreadTexts: "Unread Texts"
        case .history: "History"
        }
    }
    var emptyTitle: String { isUnread ? "All caught up" : "No history yet" }
    var emptyMessage: String {
        switch self {
        case .unreadLinks: "Links from your selected conversation or added here will appear here."
        case .unreadTexts: "Create a text here or collect one on Mac. Texts stay on this device."
        case .history: "Read and dismissed items stay here so they can be found again."
        }
    }
}

private struct LibraryRow: View {
    let item: LibraryItem; let tab: LibraryTab; let isSelected: Bool; let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: tab.isUnread ? (item.isText ? "text.bubble" : "book.closed") :
                        (item.state == .read ? "checkmark.circle" : "minus.circle"))
                    .font(.body)
                    .foregroundStyle(tab.isUnread ? Color("ReadingAccent") : Color.secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.displayTitle).font(.body.weight(.medium)).lineLimit(2)
                    if item.summaryUnavailable == true {
                        Text("Summary unavailable").font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 5) {
                        Text(item.domain).lineLimit(1)
                        Text("·")
                        Text(item.latestDate.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                            .lineLimit(1)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
#if os(iOS)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
#endif
            }
            .contentShape(Rectangle())
            .padding(.vertical, 9)
            .frame(minHeight: 64)
        }
        .buttonStyle(RowPressStyle(selected: isSelected))
        .accessibilityLabel("\(item.displayTitle), \(item.domain)")
    }
}

private struct RowPressStyle: ButtonStyle {
    let selected: Bool
    func makeBody(configuration: Configuration) -> some View { configuration.label.background(RoundedRectangle(cornerRadius: 10).fill(selected ? Color.green.opacity(0.14) : (configuration.isPressed ? Color.primary.opacity(0.08) : .clear))).scaleEffect(configuration.isPressed ? 0.985 : 1).animation(nil, value: configuration.isPressed) }
}

#if os(macOS)
/// Keep status outside NavigationSplitView: sidebar collapse and sidebar List
/// layout must not hide collection results or errors.
#if os(macOS)
/// Keep the complete service result in details. Only known diagnostic clauses
/// are condensed; unknown and actionable service messages remain visible.
private struct CollectionStatusPresentation {
    let result: String
    var summary: String {
        let parts = result.components(separatedBy: " · ")
        if result.hasPrefix("Collection failed") { return "Collection failed" }
        guard parts.first?.contains(" new link") == true else {
            return parts.filter { !$0.hasPrefix("Local build:") }.joined(separator: " · ")
        }
        return parts.filter {
            !$0.hasSuffix(" messages") && !$0.hasSuffix(" message") &&
            !$0.contains(" sent by you") && !$0.contains(" links found") && !$0.contains(" link found") &&
            !$0.contains("not fully decoded") && !$0.hasPrefix("Local build:")
        }.joined(separator: " · ")
    }
    var unresolved: String? {
        guard let clause = result.components(separatedBy: " · ").first(where: { $0.contains("not fully decoded") }),
              let count = clause.split(separator: " ").first, Int(count) != nil else { return nil }
        return "\(count) unresolved messages"
    }
    var attention: String? {
        let parts = result.components(separatedBy: " · ")
        if result.hasPrefix("Collection failed") { return parts.dropFirst().joined(separator: " · ") }
        // Preserve the collector's suggested next step even when counts are condensed.
        if let range = result.range(of: "Check ") { return String(result[range.lowerBound...]) }
        return nil
    }
}

private struct MacLibraryStatus: View {
    @Bindable var model: LibraryModel
    @Binding var showingDownloads: Bool
    @Binding var showingCollection: Bool
    let setup: () -> Void
    let importMonth: () -> Void
    let removeDownloads: () -> Void

    var body: some View {
        let collection = CollectionStatusPresentation(result: model.collectionStatus)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 18) {
                Button { showingDownloads = false; showingCollection.toggle() } label: {
                    HStack(spacing: 6) {
                        if model.collectionActivity != nil { ProgressView().controlSize(.mini).accessibilityHidden(true) }
                        else { Image(systemName: collection.attention == nil ? "arrow.clockwise" : "exclamationmark.triangle") }
                        Text(model.collectionActivity ?? collection.summary)
                        if let unresolved = collection.unresolved {
                            Text(unresolved).foregroundStyle(.orange)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityLabel("Collection: \(model.collectionActivity ?? collection.summary)\(collection.unresolved.map { " · " + $0 } ?? "")")
                .accessibilityIdentifier("collection-status-button")
                .popover(isPresented: $showingCollection, arrowEdge: .top) {
                    CollectionDetails(model: model,
                        setup: { showingCollection = false; setup() },
                        importMonth: { showingCollection = false; importMonth() })
                }
                Spacer(minLength: 0)
                Button { showingCollection = false; showingDownloads.toggle() } label: {
                    DownloadStatusLabel(summary: model.downloads)
                }
                .accessibilityIdentifier("downloads-status-button")
                .popover(isPresented: $showingDownloads, arrowEdge: .top) {
                    DownloadDetails(model: model) { showingDownloads = false; removeDownloads() }
                }
            }
            .buttonStyle(.borderless)
            if let issue = model.errorMessage ?? collection.attention {
                Label(issue, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("error-status")
            }
            if !model.canMutate || model.syncStatus.contains("setup required") {
                Text(model.syncStatus).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.collectionStatus.contains("Local build:") {
                Text("Open Later after login to start collection.").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.bar)
    }
}

private struct DownloadStatusLabel: View {
    let summary: DownloadSummary
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.down.circle")
            if summary.batchTotal > 0 {
                if summary.queued > 0 && !summary.batchCancelled && !summary.storagePaused {
                    ProgressView(value: Double(summary.batchCompleted), total: Double(summary.batchTotal))
                        .frame(width: 65)
                        .accessibilityHidden(true)
                }
                Text("\(summary.batchCompleted)/\(summary.batchTotal) saved in batch")
            } else { Text("\(summary.saved) saved copies") }
            if summary.queued > 0 { Text("\(summary.queued) queued") }
            if summary.batchCancelled { Text("Batch cancelled") }
            if summary.storagePaused { Text("Storage unavailable").foregroundStyle(.orange) }
            if summary.failed > 0 { Text("\(summary.failed) failed").foregroundStyle(.orange) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.leading)
    }
}

private struct DownloadDetails: View {
    @Bindable var model: LibraryModel
    let removeDownloads: () -> Void
    var body: some View {
        let summary = model.downloads
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Downloads").font(.title2.bold())
                if summary.batchTotal > 0 {
                    ProgressView(value: Double(summary.batchCompleted), total: Double(summary.batchTotal))
                    Text("\(summary.batchCompleted) of \(summary.batchTotal) saved in this batch")
                    if summary.batchCancelled { Text("Batch cancelled").foregroundStyle(.secondary) }
                }
                Text("\(summary.queued) queued · \(summary.failed) failed")
                if summary.storagePaused {
                    Label("Downloads paused. Storage is unavailable.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                if summary.queued > 0 {
                    Button("Cancel downloads") { Task { await model.downloadAction("cancelDownloads") } }
                        .accessibilityIdentifier("cancel-downloads-button")
                        .disabled(!model.canMutate)
                }
                if summary.failed > 0 {
                    Button("Retry failed (\(summary.failed))") { Task { await model.downloadAction("retryFailed") } }
                        .accessibilityIdentifier("retry-failed-button")
                        .disabled(!model.canMutate)
                }
                if summary.unmetered {
                    Button("Download all now") { Task { await model.downloadAction("downloadAll") } }
                        .accessibilityIdentifier("download-all-button")
                        .disabled(!model.canMutate)
                } else {
                    Menu("Download all now") {
                        Button("Wait for Wi-Fi") { Task { await model.downloadAction("downloadAll") } }
                        Button("Download using cellular") { Task { await model.downloadAction("downloadAll", allowsCellular: true) } }
                    }
                    .accessibilityIdentifier("download-all-button")
                    .disabled(!model.canMutate)
                }
                Divider()
                Text("On this Mac").font(.headline)
                Text("\(summary.saved) saved copies · \(ByteCountFormatter.string(fromByteCount: summary.bytes, countStyle: .file))")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("download-storage")
                Button("Remove all downloads…", role: .destructive, action: removeDownloads)
                    .disabled(summary.saved == 0 || !model.canMutate)
                    .accessibilityIdentifier("remove-all-downloads-button")
                Text("Removing downloads keeps your library links and reading history.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 360, height: 360)
    }
}

private struct CollectionDetails: View {
    @Bindable var model: LibraryModel
    let setup: () -> Void
    let importMonth: () -> Void
    var body: some View {
        let presentation = CollectionStatusPresentation(result: model.collectionStatus)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Collection").font(.title2.bold())
                if let activity = model.collectionActivity { ProgressView(activity).controlSize(.small) }
                Text(presentation.summary)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("collection-status")
                if let unresolved = presentation.unresolved { Text(unresolved).foregroundStyle(.orange) }
                if let error = model.errorMessage ?? presentation.attention {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
                Button("Collect now", systemImage: "arrow.clockwise") { Task { await model.collectNow() } }
                    .disabled(model.isBusy || !model.canMutate)
                    .accessibilityIdentifier("collection-detail-collect")
                Divider()
                Button("Import previous month…", systemImage: "calendar.badge.plus", action: importMonth)
                    .disabled(model.isBusy || !model.canMutate)
                Button("Collection setup…", systemImage: "person.crop.circle.badge.plus", action: setup)
                DisclosureGroup("Diagnostics") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(model.collectionStatus)
                        Text(model.syncStatus)
                        Text(model.isDemo ? "Demo data · no personal Messages or cloud access" : "Collection reads only the selected self-conversation on this Mac.")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                    .textSelection(.enabled)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 390, height: 360)
    }
}
#endif

/// Keep controls outside the scrolling region so large address books cannot
/// determine the sheet's height or hide its dismissal and search controls.
private struct CollectionSetupView: View {
    @Bindable var model: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var choices: [ConversationChoice] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.conversations.filter { term.isEmpty || $0.title.localizedStandardContains(term) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Collection setup").font(.title2.bold())
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("Choose your self-conversation. This Mac reads links and non-link texts only from that conversation. Texts stay on this Mac. Grant the installed collector Full Disk Access before loading conversations.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Search by name, phone number, or email", text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Search conversations")
                .accessibilityIdentifier("conversation-search")
            Text(choices.count == 1 ? "1 conversation" : "\(choices.count) conversations")
                .font(.caption).foregroundStyle(.secondary)
            if model.conversations.isEmpty {
                ContentUnavailableView("Choose a conversation", systemImage: "bubble.left.and.bubble.right",
                    description: Text("Load conversations to find your self-conversation."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if choices.isEmpty {
                ContentUnavailableView("No matching conversations", systemImage: "magnifyingglass",
                    description: Text("Try a different name, phone number, or email."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(choices) { choice in
                    Button {
                        Task {
                            await model.selectConversation(choice.id)
                            if model.errorMessage == nil { dismiss() }
                        }
                    } label: {
                        HStack {
                            Text(choice.title).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer()
                            if choice.id == model.selectedConversationID {
                                Image(systemName: "checkmark").accessibilityLabel("Selected")
                            }
                        }.frame(maxWidth: .infinity, minHeight: 38).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("conversation-\(choice.id)")
                    .disabled(model.isBusy || !model.canMutate)
                }
                .listStyle(.inset)
                .accessibilityIdentifier("conversation-list")
            }
            if let error = model.errorMessage {
                Text(error).font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Load conversations") { Task { await model.loadConversations() } }
                    .accessibilityIdentifier("load-conversations")
                    .disabled(model.isBusy || !model.canMutate)
                if model.isBusy { ProgressView().controlSize(.small).accessibilityLabel("Loading") }
                Spacer()
                Button("Enable background collection") { Task { await model.enableBackground() } }
                    .accessibilityIdentifier("enable-background")
                    .disabled(model.isBusy)
            }
        }
        .padding(20)
        .frame(width: 560, height: 560)
    }
}
#endif
