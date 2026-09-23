import SwiftUI

/// Notes are fetched only for the open item; ordinary snapshots never carry them.
struct ItemNotesSection: View {
    @Bindable var model: LibraryModel
    let item: LibraryItem
    var expandRequest: UUID? = nil
    @State private var notes: String?
    @State private var showingEditor = false
    @State private var notesExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $notesExpanded) {
            VStack(alignment: .leading, spacing: 10) {
                if let notes, !notes.isEmpty {
                    Text(verbatim: notes).textSelection(.enabled)
                        .accessibilityIdentifier("notes-preview")
                } else if notes == nil && !model.canMutate {
                    Text("Notes are unavailable until this account reconnects.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if notes != nil {
                    Button(notes?.isEmpty == true ? "Add notes" : "Edit notes") { showingEditor = true }
                        .accessibilityIdentifier("edit-notes")
                        .disabled(!model.canMutate)
                } else if model.canMutate {
                    Button("Load notes") { Task { await load() } }
                }
                Text("Notes stay on this device.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.top, 8)
        } label: {
            Text(notes?.isEmpty == false ? "Notes · Saved" : "Notes")
                .font(.headline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: item.id + String(model.accountGeneration)) { notes = nil; await load() }
        .onChange(of: expandRequest) { _, request in if request != nil { notesExpanded = true } }
        .onChange(of: model.accountGeneration) { _, _ in showingEditor = false; notes = nil }
        .sheet(isPresented: $showingEditor) {
            NotesEditor(model: model, item: item, original: notes ?? "") { notes = $0 }
        }
    }
    private func load() async {
        let generation = model.accountGeneration
        let value = await model.loadNotes(for: item, expectedGeneration: generation)
        if generation == model.accountGeneration { notes = value }
    }
}

private struct NotesEditor: View {
    @Bindable var model: LibraryModel
    let item: LibraryItem
    let original: String
    let saved: (String) -> Void
    @State private var draft: String
    @State private var generation: UInt64
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    init(model: LibraryModel, item: LibraryItem, original: String, saved: @escaping (String) -> Void) {
        self.model = model; self.item = item; self.original = original; self.saved = saved
        _draft = State(initialValue: original)
        _generation = State(initialValue: model.accountGeneration)
    }
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextEditor(text: $draft).font(.body)
                    .accessibilityLabel("Notes").accessibilityIdentifier("notes-editor")
                    .disabled(saving)
                Text("Saved only on this device. Notes do not sync.")
                    .font(.caption).foregroundStyle(.secondary)
                if let error = model.errorMessage { Text(error).font(.callout).foregroundStyle(.red) }
            }.padding()
            .navigationTitle("Notes")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saving = true
                        Task {
                            if await model.saveNotes(draft, for: item, replacing: original, expectedGeneration: generation) {
                                saved(draft); dismiss()
                            }
                            saving = false
                        }
                    }.disabled(saving || model.isBusy || !model.canMutate)
                        .accessibilityIdentifier("save-notes")
                }
            }
        }
        .interactiveDismissDisabled()
#if os(macOS)
        .frame(width: 600, height: 560)
#endif
    }
}

struct CreateItemSheet: View {
    @Bindable var model: LibraryModel
    let isText: Bool
    let created: (String) -> Void
    @State private var generation: UInt64
    @State private var value = ""
    @State private var notes = ""
    @State private var requestID = UUID().uuidString
    @State private var submitted = false
    @State private var saving = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    init(model: LibraryModel, isText: Bool, created: @escaping (String) -> Void) {
        self.model = model; self.isText = isText; self.created = created
        _generation = State(initialValue: model.accountGeneration)
    }

    private var valid: Bool {
        if isText { return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: cleaned) else { return false }
        return ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host != nil && cleaned.utf8.count <= 16_384
    }
    var body: some View {
        NavigationStack {
            Form {
                Section(isText ? "Text" : "Link") {
                    if isText {
                        TextEditor(text: $value).frame(minHeight: 130)
                            .accessibilityLabel("Text").accessibilityIdentifier("new-text")
                    } else {
                        TextField("URL", text: $value, prompt: Text("https://example.com"))
                            .accessibilityLabel("Link URL").accessibilityIdentifier("new-link-url")
#if os(iOS)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
#endif
                    }
                }.disabled(submitted)
                Section("Notes") {
                    TextEditor(text: $notes).frame(minHeight: 150)
                        .accessibilityLabel("Notes").accessibilityIdentifier("new-item-notes")
                }.disabled(submitted)
                Section {
                    Text(isText ? "This text and its notes stay on this device." : "Links use your existing sync settings. Notes stay on this device.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let error {
                        Text(error).foregroundStyle(.red)
                        Text("Retry confirms the same item without creating a duplicate.").font(.caption)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isText ? "New Text" : "New Link")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(submitted ? "Retry" : "Create") {
                        submitted = true; saving = true; error = nil
                        Task {
                            if let id = await model.createItem(url: isText ? nil : value, text: isText ? value : nil,
                                                               notes: notes, requestID: requestID, expectedGeneration: generation) {
                                created(id); dismiss()
                            } else { error = model.errorMessage ?? "The item could not be saved. Please retry." }
                            saving = false
                        }
                    }.disabled(!valid || saving || model.isBusy || !model.canMutate)
                        .accessibilityIdentifier("confirm-create-item")
                }
            }
        }
        .interactiveDismissDisabled()
#if os(macOS)
        .frame(width: 560, height: 610)
#endif
    }
}
