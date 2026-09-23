import SwiftUI

enum CategoryFilter: Hashable {
    case all
    case uncategorized
    case category(String)
}

struct CategoryFilterPicker: View {
    @Binding var selection: CategoryFilter
    let categories: [Category]

    var body: some View {
        Picker("Categories", selection: $selection) {
            Text("All items").tag(CategoryFilter.all)
            Text("Uncategorized").tag(CategoryFilter.uncategorized)
            if !categories.isEmpty { Divider() }
            ForEach(categories) { category in
                Label(CategoryProjection.path(for: category, in: categories), systemImage: "tag.fill")
                    .tag(CategoryFilter.category(category.id))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("category-filter-picker")
    }
}

struct CategoryManagerView: View {
    @Bindable var model: LibraryModel
    var body: some View {
#if os(macOS)
        CompactCategoryManager(model: model)
#else
        PhoneCategoryManager(model: model)
#endif
    }
}

private struct PhoneCategoryManager: View {
    @Bindable var model: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var showingEditor = false
    @State private var editingCategory: Category?
    @State private var editingGeneration: UInt64 = 0
    @State private var deletingGeneration: UInt64 = 0
    @State private var deletingCategory: Category?

    var body: some View {
        let generation = model.accountGeneration
        NavigationStack {
            List {
                if let error = model.errorMessage {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("category-manager-error")
                    }
                }
                Section {
                    if model.categories.isEmpty {
                        ContentUnavailableView("No categories", systemImage: "tag", description: Text("Create a category to organize saved links."))
                    } else {
                        ForEach(model.categories) { category in
                            HStack(spacing: 12) {
                                CategorySwatch(color: category.color)
                                Text(CategoryProjection.path(for: category, in: model.categories))
                                Spacer()
                                Button("Edit") {
                                    editingCategory = category
                                    editingGeneration = generation
                                    showingEditor = true
                                }
                                .buttonStyle(.borderless)
                                .disabled(model.isBusy || !model.canMutate)
                                .accessibilityIdentifier("category-edit-\(category.id)")
                                Button { deletingGeneration = generation; deletingCategory = category } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.red)
                                .disabled(model.isBusy || !model.canMutate)
                                .accessibilityLabel("Delete \(category.name)")
                                .accessibilityIdentifier("category-delete-\(category.id)")
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } header: {
                    Text("Categories")
                } footer: {
                    Text("Deleting a category keeps the links in your library; its subcategories move to the top level.")
                }
            }
            .navigationTitle("Manage categories")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { editingCategory = nil; editingGeneration = generation; showingEditor = true } label: {
                        Label("New category", systemImage: "plus")
                    }
                    .disabled(model.isBusy || !model.canMutate)
                    .accessibilityIdentifier("category-create-button")
                }
            }
            .sheet(isPresented: $showingEditor) {
                CategoryEditorView(model: model, category: editingCategory, editingGeneration: editingGeneration)
            }
            .alert("Delete category?", isPresented: Binding(get: { deletingCategory != nil }, set: { if !$0 { deletingCategory = nil } })) {
                Button("Delete", role: .destructive) {
                    if let category = deletingCategory {
                        let expectedGeneration = deletingGeneration
                        Task { await model.deleteCategory(category, expectedGeneration: expectedGeneration) }
                    }
                    deletingCategory = nil
                }
                Button("Cancel", role: .cancel) { deletingCategory = nil }
            } message: {
                Text("Links stay in your library. Subcategories move to the top level and keep their assigned links.")
            }
        }
#if os(macOS)
        .frame(minWidth: 360, minHeight: 300)
#endif
    }
}

private struct CategoryEditorView: View {
    @Bindable var model: LibraryModel
    let category: Category?
    let editingGeneration: UInt64
    var body: some View {
#if os(macOS)
        CompactCategoryEditor(model: model, category: category, editingGeneration: editingGeneration)
#else
        PhoneCategoryEditor(model: model, category: category, editingGeneration: editingGeneration)
#endif
    }
}

private struct PhoneCategoryEditor: View {
    @Bindable var model: LibraryModel
    let category: Category?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    let editingGeneration: UInt64
    @State private var color: String?
    @State private var parentID: String?

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var nameTooLong: Bool { trimmedName.utf8.count > 160 }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Category name", text: $name)
                        .accessibilityIdentifier("category-name-field")
                    Text("Keep the name short and recognizable.")
                        .font(.caption).foregroundStyle(nameTooLong ? .red : .secondary)
                    if nameTooLong {
                        Text("Shorten the name before saving.")
                            .font(.caption).foregroundStyle(.red)
                    }
                }
                if let error = model.errorMessage {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("category-editor-error")
                    }
                }
                Section("Location") {
                    Picker("Parent category", selection: $parentID) {
                        Text("None — top level").tag(nil as String?)
                        ForEach(model.categories.filter {
                            !CategoryProjection.descendantIDs(of: category?.id ?? "", in: model.categories).contains($0.id)
                        }) { parent in
                            Text(CategoryProjection.path(for: parent, in: model.categories)).tag(Optional(parent.id))
                        }
                    }
                    .accessibilityIdentifier("category-parent-picker")
                    Text("A parent includes links from all its subcategories.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Color") {
                    Picker("Color", selection: Binding(get: { color ?? "none" }, set: { color = $0 == "none" ? nil : $0 })) {
                        Text("None").tag("none")
                        ForEach(Category.colors, id: \.self) { value in
                            HStack(spacing: 8) {
                                CategorySwatch(color: value)
                                Text(value.capitalized)
                            }
                            .tag(value)
                        }
                    }
                    .accessibilityIdentifier("category-color-picker")
                }
            }
            .navigationTitle(category == nil ? "New category" : "Edit category")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(category == nil ? "Create" : "Save") {
                        Task {
                            await model.setCategory(id: category?.id ?? UUID().uuidString, name: trimmedName, color: color, parentID: parentID, expectedGeneration: editingGeneration)
                            if model.accountGeneration == editingGeneration && model.errorMessage == nil { dismiss() }
                        }
                    }
                    .disabled(trimmedName.isEmpty || nameTooLong || model.isBusy || !model.canMutate)
                    .accessibilityIdentifier("category-save-button")
                }
            }
            .onChange(of: model.accountGeneration) { _, _ in dismiss() }
            .onAppear {
                name = category?.name ?? ""
                color = category?.color
                parentID = category?.parentID
            }
        }
#if os(macOS)
        .frame(width: 460, height: 430)
#endif
    }
}

struct CategoryAssignmentMenu: View {
    @Bindable var model: LibraryModel
    let item: LibraryItem
    var compactLabel = false
    @State private var showingCategoryEditor = false

    private var assignedIDs: Set<String> {
        Set(model.assignments.filter { $0.url == item.url }.map(\.categoryID))
    }
    private var assignedNames: [String] {
        model.categories.filter { assignedIDs.contains($0.id) }.map(\.name)
    }

    var body: some View {
        let generation = model.accountGeneration
        Menu {
            if model.categories.isEmpty {
                Text("No categories yet")
            } else {
                ForEach(model.categories) { category in
                    Button {
                        Task {
                            await model.assignCategory(category, to: item, assigned: !assignedIDs.contains(category.id), expectedGeneration: generation)
                        }
                    } label: {
                        Label {
                            Text(CategoryProjection.path(for: category, in: model.categories))
                        } icon: {
                            Image(systemName: assignedIDs.contains(category.id) ? "checkmark.circle.fill" : "circle")
                        }
                    }
                    .accessibilityIdentifier("category-toggle-\(category.id)")
                    .disabled(model.isBusy || !model.canMutate)
                }
            }
            Divider()
            Button("New category", systemImage: "plus") { showingCategoryEditor = true }
                .accessibilityIdentifier("assignment-new-category")
            Text("Links can have multiple categories")
                .font(.caption)
        } label: {
            if compactLabel {
                Image(systemName: "tag").accessibilityLabel("Categories")
            } else {
                Label(assignedNames.isEmpty ? "Categories" : "Categories (\(assignedNames.count))", systemImage: "tag")
            }
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("category-assignment-menu")
        .accessibilityValue(assignedNames.isEmpty ? "None assigned" : assignedNames.joined(separator: ", "))
        .disabled(model.isBusy || !model.canMutate)
        .sheet(isPresented: $showingCategoryEditor) {
            CategoryEditorView(model: model, category: nil, editingGeneration: model.accountGeneration)
        }
    }
}

struct CategorySwatch: View {
    let color: String?
    var body: some View {
        Circle()
            .fill(categoryColor(color))
            .frame(width: 12, height: 12)
            .accessibilityHidden(true)
    }
}

func categoryColor(_ value: String?) -> Color {
    switch value {
    case "green": return .green
    case "blue": return .blue
    case "orange": return .orange
    case "purple": return .purple
    case "gray": return .gray
    default: return .secondary
    }
}

/// Native disclosure controls keep hierarchy navigation keyboard accessible.
struct CategorySidebarTree<Row: View>: View {
    let categories: [Category]
    let parentID: String?
    @ViewBuilder let row: (Category, (() -> Void)?) -> Row

    var body: some View {
        ForEach(categories.filter { $0.parentID == parentID }) { category in
            CategorySidebarBranch(categories: categories, category: category, row: row)
        }
    }
}

private struct CategorySidebarBranch<Row: View>: View {
    let categories: [Category]
    let category: Category
    @ViewBuilder let row: (Category, (() -> Void)?) -> Row
    @State private var expanded = true

    var body: some View {
        if categories.contains(where: { $0.parentID == category.id }) {
            DisclosureGroup(isExpanded: $expanded) {
                CategorySidebarTree(categories: categories, parentID: category.id, row: row)
            } label: { row(category, { expanded = true }) }
        } else {
            row(category, nil)
        }
    }
}

#if os(macOS)
/// The manager and its editor share a single presentation and account lifetime.
private struct CompactCategoryManager: View {
    @Bindable var model: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var category: Category?
    @State private var generation: UInt64 = 0

    var body: some View {
        Group {
            if editing {
                CompactCategoryEditor(model: model, category: category, editingGeneration: generation) {
                    editing = false
                }
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Categories").font(.title2.bold())
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if let error = model.errorMessage {
                                Label(error, systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.red)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("category-manager-error")
                            }
                            if model.categories.isEmpty {
                                Text("Create a category to organize saved links.")
                                    .foregroundStyle(.secondary)
                                    .padding(.vertical, 16)
                            }
                            ForEach(model.categories.sorted {
                                CategoryProjection.path(for: $0, in: model.categories)
                                    < CategoryProjection.path(for: $1, in: model.categories)
                            }) { category in
                                HStack(spacing: 10) {
                                    CategorySwatch(color: category.color)
                                    Text(CategoryProjection.path(for: category, in: model.categories))
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 12)
                                    Button("Edit") { edit(category) }
                                        .accessibilityLabel("Edit \(category.name)")
                                        .accessibilityIdentifier("category-edit-\(category.id)")
                                        .disabled(model.isBusy || !model.canMutate)
                                }
                                .padding(.vertical, 3)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(idealHeight: min(300, CGFloat(max(1, model.categories.count)) * 44 + 24), maxHeight: 300)
                    Divider()
                    HStack {
                        Button("New category", systemImage: "plus") { edit(nil) }
                            .disabled(model.isBusy || !model.canMutate)
                            .accessibilityIdentifier("category-create-button")
                        Spacer()
                        Button("Done") { dismiss() }
                            .keyboardShortcut(.cancelAction)
                    }
                }
                .padding(20)
                .frame(width: 440)
            }
        }
        .onChange(of: model.accountGeneration) { _, _ in dismiss() }
    }

    private func edit(_ value: Category?) {
        category = value
        generation = model.accountGeneration
        editing = true
    }
}

private struct CompactCategoryEditor: View {
    @Bindable var model: LibraryModel
    let category: Category?
    let editingGeneration: UInt64
    var onFinish: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    @State private var name = ""
    @State private var color: String?
    @State private var parentID: String?
    @State private var confirmingDelete = false
    @State private var saving = false

    init(model: LibraryModel, category: Category?, editingGeneration: UInt64, onFinish: (() -> Void)? = nil) {
        self.model = model
        self.category = category
        self.editingGeneration = editingGeneration
        self.onFinish = onFinish
        _name = State(initialValue: category?.name ?? "")
        _color = State(initialValue: category?.color)
        _parentID = State(initialValue: category?.parentID)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var nameTooLong: Bool { trimmedName.utf8.count > 160 }
    private var disabled: Bool { saving || model.isBusy || !model.canMutate || model.accountGeneration != editingGeneration }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(category == nil ? "New category" : "Edit category").font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Name")
                        TextField("", text: $name)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Name")
                            .accessibilityIdentifier("category-name-field")
                            .focused($nameFocused)
                        if nameTooLong {
                            Text("Shorten the name before saving.")
                                .font(.callout).foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Picker("Inside", selection: $parentID) {
                            Text("Top level").tag(nil as String?)
                            ForEach(model.categories.filter {
                                !CategoryProjection.descendantIDs(of: category?.id ?? "", in: model.categories).contains($0.id)
                            }) { parent in
                                Text(CategoryProjection.path(for: parent, in: model.categories)).tag(Optional(parent.id))
                            }
                        }
                        .accessibilityIdentifier("category-parent-picker")
                        Text("Parent categories include their subcategories’ links.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    CategoryColorChoices(selection: $color)
                    CategorySidebarPreview(name: trimmedName, color: color,
                        parent: model.categories.first { $0.id == parentID }.map {
                            CategoryProjection.path(for: $0, in: model.categories)
                        })
                }
                .padding(2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(idealHeight: 300, maxHeight: 340)
            if let error = model.errorMessage {
                ScrollView {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 70)
                .accessibilityIdentifier("category-editor-error")
            }
            Divider()
            HStack {
                if let category {
                    Button("Delete…", role: .destructive) { confirmingDelete = true }
                        .disabled(disabled)
                        .accessibilityIdentifier("category-delete-\(category.id)")
                }
                Spacer()
                Button("Cancel") { finish() }
                Button(category == nil ? "Create" : "Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmedName.isEmpty || nameTooLong || disabled)
                    .accessibilityIdentifier("category-save-button")
            }
        }
        .padding(20)
        .frame(width: 440)
        .onExitCommand(perform: finish)
        .defaultFocus($nameFocused, true)
        .task {
            // The manager's button releases focus after replacing its content.
            await Task.yield()
            nameFocused = true
        }
        .onChange(of: model.accountGeneration) { _, _ in dismiss() }
        .alert("Delete category?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) {
                guard let category, !disabled else { return }
                saving = true
                Task {
                    await model.deleteCategory(category, expectedGeneration: editingGeneration)
                    saving = false
                    if model.accountGeneration == editingGeneration && model.errorMessage == nil { finish() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Links stay in your library. Subcategories move to the top level and keep their assigned links. Deleting this category cannot be undone.")
        }
    }

    private func finish() {
        if let onFinish { onFinish() } else { dismiss() }
    }

    private func save() {
        guard !trimmedName.isEmpty, !nameTooLong, !disabled else { return }
        saving = true
        Task {
            await model.setCategory(id: category?.id ?? UUID().uuidString, name: trimmedName,
                color: color, parentID: parentID, expectedGeneration: editingGeneration)
            saving = false
            if model.accountGeneration == editingGeneration && model.errorMessage == nil { finish() }
        }
    }
}

private struct CategoryColorChoices: View {
    @Binding var selection: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Color")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(["none"] + Category.colors, id: \.self) { value in
                    let color = value == "none" ? nil : value
                    let selected = selection == color
                    Button { selection = color } label: {
                        HStack(spacing: 6) {
                            CategorySwatch(color: color)
                            Text(value.capitalized)
                            Spacer(minLength: 0)
                            Image(systemName: "checkmark").opacity(selected ? 1 : 0)
                        }
                        .padding(.vertical, 3)
                    }
                    .buttonStyle(.bordered)
                    .tint(selected ? Color.accentColor : .secondary)
                    .accessibilityLabel(value.capitalized)
                    .accessibilityValue(selected ? "Selected" : "Not selected")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("category-color-\(value)")
                }
            }
        }
    }
}

private struct CategorySidebarPreview: View {
    let name: String
    let color: String?
    let parent: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sidebar preview").font(.caption).foregroundStyle(.secondary)
            if let parent { Text(parent).font(.caption).foregroundStyle(.secondary) }
            HStack(spacing: 8) {
                CategorySwatch(color: color)
                Text(name.isEmpty ? "New category" : name)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, parent == nil ? 0 : 16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("category-sidebar-preview")
    }
}
#endif
