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
    @Environment(\.colorScheme) private var colorScheme
    @State private var showingImportConfirmation = false

    init(model: LibraryModel) { _model = Bindable(model) }

    private var filteredItems: [LibraryItem] {
        let wanted: Set<ReadingState> = tab.isUnread ? [.unread] : [.read, .dismissed]
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return model.items.filter { item in
            let categoryMatch: Bool = {
                switch categoryFilter {
                case .all: return true
                case .uncategorized: return !item.isText && !model.assignments.contains { $0.url == item.url }
                case .category(let id): return model.assignments.contains { $0.url == item.url && $0.categoryID == id }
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
                CollectionStatusFooter(collection: model.collectionStatus, sync: model.syncStatus,
                    activity: model.collectionActivity, error: model.errorMessage)
                    .fixedSize(horizontal: false, vertical: true)
            }
#else
            phoneLayout
#endif
        }
        .task { await model.refresh() }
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
        .safeAreaInset(edge: .bottom) { undoBar }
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
                    ForEach(model.categories) { category in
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
                .searchable(text: $query, placement: .sidebar, prompt: "Search links and texts")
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
                itemList
            }
                .navigationTitle("Library")
                .searchable(text: $query, prompt: "Search links and texts")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { tabPicker }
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
                .sheet(item: selectedBinding) { item in detail(item).presentationDetents([.large]) }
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
                if filteredItems.isEmpty && !tab.isUnread {
                    let categoryIsFiltered = categoryFilter != .all
                    ContentUnavailableView(categoryIsFiltered ? "No links in this category" : (query.isEmpty ? tab.emptyTitle : "No matching items"), systemImage: categoryIsFiltered ? "tag" : (query.isEmpty ? (tab.isUnread ? "tray" : "clock.arrow.circlepath") : "magnifyingglass"), description: Text(categoryIsFiltered ? "Choose another category or show all links." : (query.isEmpty ? tab.emptyMessage : "Try different words, a URL, or a domain.")))
                        .accessibilityIdentifier("empty-state")
                } else {
                    List(selection: $selectedID) {
                        if tab.isUnread {
                            Section(tab.title) {
                                itemRows(filteredItems)
                                if filteredItems.isEmpty {
                                    Text(tab == .unreadLinks
                                         ? (query.isEmpty ? "No unread links" : "No matching links")
                                         : (query.isEmpty ? "No unread texts" : "No matching texts"))
                                        .foregroundStyle(.secondary)
                                }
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
    private var tabPicker: some View { Picker("View", selection: $tab) { ForEach(LibraryTab.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu).accessibilityIdentifier("tab-picker") }
    private var phoneStatus: some View {
#if os(iOS)
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) { Image(systemName: "arrow.triangle.2.circlepath"); Text(model.syncStatus).fontWeight(.medium) }
            Text(model.collectionStatus).font(.caption).foregroundStyle(.secondary)
            if model.isDemo { Text("Demo data · no personal Messages or cloud access").font(.caption2).foregroundStyle(.secondary) }
            if let error = model.errorMessage { Label(error, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("error-status") }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.vertical, 10).background(.thinMaterial)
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
        return Group { if model.undoEventID != nil { HStack { Text(model.undoMessage ?? "Action completed").font(.subheadline); Spacer(); Button("Undo") { Task { await model.undo(expectedGeneration: generation) } }.buttonStyle(.bordered).accessibilityIdentifier("undo-button"); Button { model.clearUndo() } label: { Image(systemName: "xmark") }.buttonStyle(.plain).accessibilityLabel("Dismiss undo") }.padding(.horizontal, 16).padding(.vertical, 10).background(.regularMaterial).clipShape(RoundedRectangle(cornerRadius: 14)).padding(.horizontal, 12).shadow(radius: 6, y: 2) } }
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
    private func statusCard(title: String, message: String, color: Color) -> some View { Label { VStack(alignment: .leading) { Text(title).fontWeight(.semibold); Text(message).font(.footnote) } } icon: { Image(systemName: "exclamationmark.triangle.fill") }.foregroundStyle(color).padding().frame(maxWidth: .infinity, alignment: .leading).background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12)) }
}

private enum LibraryTab: String, CaseIterable, Identifiable {
    case unreadLinks, unreadTexts, history
    var id: String { rawValue }
    var isUnread: Bool { self != .history }
    var title: String {
        switch self {
        case .unreadLinks: "Unread Links"
        case .unreadTexts: "Unread Texts"
        case .history: "History"
        }
    }
    var emptyTitle: String { isUnread ? "All caught up" : "No history yet" }
    var emptyMessage: String {
        isUnread ? "New items from your selected conversation will appear here."
            : "Read and dismissed items stay here so they can be found again."
    }
}

private struct LibraryRow: View {
    let item: LibraryItem; let tab: LibraryTab; let isSelected: Bool; let action: () -> Void
    var body: some View { Button(action: action) { HStack(spacing: 14) { Image(systemName: tab.isUnread ? (item.isText ? "text.bubble" : "book.closed") : (item.state == .read ? "checkmark.circle" : "minus.circle")).font(.title3).foregroundStyle(tab.isUnread ? Color("ReadingAccent") : Color.secondary).frame(width: 28); VStack(alignment: .leading, spacing: 4) { Text(item.displayTitle).font(.headline).lineLimit(2); Text("\(item.domain) · \(item.latestDate.formatted(date: .abbreviated, time: .shortened))").font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }; Spacer(); Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary) }.contentShape(Rectangle()).padding(.vertical, 9).frame(minHeight: 64) }.buttonStyle(RowPressStyle(selected: isSelected)).accessibilityLabel("\(item.displayTitle), \(item.domain)") }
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
