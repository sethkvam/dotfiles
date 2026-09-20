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
                downloadControls.padding(.horizontal, 12).padding(.vertical, 6)
                Divider()
                CollectionStatusFooter(collection: model.collectionStatus, sync: model.syncStatus,
                    activity: model.collectionActivity, error: model.errorMessage)
                    .fixedSize(horizontal: false, vertical: true)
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
                    CategorySidebarTree(categories: model.categories, parentID: nil) { category in
                        categorySidebarRow(category.name, systemImage: "tag", filter: .category(category.id))
                    }
                    Button { showingCategoryManager = true } label: {
                        Label("Manage categories", systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sidebar-manage-categories")
                }
            }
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
            ToolbarItem(placement: .automatic) {
                Menu {
                    setupActions
                    Divider()
                    Button("Manage categories", systemImage: "tag") { showingCategoryManager = true }
                        .accessibilityIdentifier("manage-categories-button")
                } label: { Label("Library actions", systemImage: "ellipsis.circle") }
            }
        }
        .task { selectedID = selectedID ?? filteredItems.first?.id }
        .onChange(of: filteredItems.map(\.id)) { _, ids in
            if selectedID == nil || !ids.contains(selectedID!) { self.selectedID = ids.first }
        }
    }

    private func categorySidebarRow(_ title: String, systemImage: String, filter: CategoryFilter) -> some View {
        Button {
            if tab == .unreadTexts { tab = .unreadLinks }
            categoryFilter = filter
        } label: {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer(minLength: 4)
                if tab != .unreadTexts && categoryFilter == filter {
                    Image(systemName: "checkmark").foregroundStyle(Color("ReadingAccent"))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
            if model.undoEventID != nil {
                HStack(spacing: 10) {
                    Text(model.undoMessage ?? "Action completed")
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Undo") { Task { await model.undo(expectedGeneration: generation) } }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("undo-button")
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
private struct CollectionStatusFooter: View {
    let collection: String
    let sync: String
    let activity: String?
    let error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let activity {
                ProgressView(activity).controlSize(.small).font(.callout)
            }
            Text(collection).font(.callout).fontWeight(.medium)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled).accessibilityIdentifier("collection-status")
            Text(sync).font(.caption).foregroundStyle(.secondary)
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("error-status")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
    }
}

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
