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
                Label(category.name, systemImage: "tag.fill")
                    .tag(CategoryFilter.category(category.id))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("category-filter-picker")
    }
}

struct CategoryManagerView: View {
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
                                Text(category.name)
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
                    Text("Deleting a category keeps the links in your library; it only removes their category assignment.")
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
                Text("Links stay in your library and can be assigned to another category later.")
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
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    let editingGeneration: UInt64
    @State private var color: String?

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
            .navigationTitle(category == nil ? "New category" : "Rename category")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(category == nil ? "Create" : "Save") {
                        Task {
                            await model.setCategory(id: category?.id ?? UUID().uuidString, name: trimmedName, color: color, expectedGeneration: editingGeneration)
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
            }
        }
#if os(macOS)
        .frame(width: 420, height: 300)
#endif
    }
}

struct CategoryAssignmentMenu: View {
    @Bindable var model: LibraryModel
    let item: LibraryItem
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
                            Text(category.name)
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
            Label(assignedNames.isEmpty ? "Categories" : "Categories (\(assignedNames.count))", systemImage: "tag")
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
