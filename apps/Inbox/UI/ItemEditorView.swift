import SwiftUI

struct ItemEditorView: View {
    let model: InboxModel
    let item: InboxItem?
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var notes = ""
    @State private var workflow = "inbox"
    @State private var labels = ""
    @State private var urls = ""
    @State private var error = ""
    @State private var loaded = false
    @State private var requestID = UUID()

    var body: some View {
        NavigationStack {
            Form {
                Section("Capture") {
                    TextField("What’s on your mind?", text: $title, axis: .vertical)
                        .accessibilityIdentifier("draftTitle")
                    Picker("Workflow", selection: $workflow) {
                        Text("Inbox").tag("inbox"); Text("Explore").tag("explore"); Text("Implement").tag("implement")
                    }
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(4...12)
                }
                Section("Details") {
                    TextField("Labels, separated by commas", text: $labels, axis: .vertical)
                    TextField("Links, one per line", text: $urls, axis: .vertical)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                }
                Section {
                    #if os(iOS)
                    Text("Your action is kept on this device until the Mac confirms it.")
                        .font(.footnote).foregroundStyle(.secondary)
                    #else
                    Text("Your action is kept on this Mac until the inbox service confirms it.")
                        .font(.footnote).foregroundStyle(.secondary)
                    #endif
                    if !error.isEmpty { Text(error).foregroundStyle(.red) }
                }
            }
            #if os(macOS)
            .formStyle(.grouped)
            #endif
            .navigationTitle(item == nil ? "Capture" : "Edit item")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("saveDraft")
                }
            }
            .task {
                guard !loaded else { return }; loaded = true
                if let item { title = item.title; notes = item.notes; workflow = item.workflow
                    labels = item.labels.joined(separator: ", "); urls = item.urls.joined(separator: "\n") }
            }
            #if os(macOS)
            .frame(minWidth: 560, minHeight: 500)
            #endif
        }
    }
    private func save() {
        let changes = ItemChanges(title: title.trimmingCharacters(in: .whitespacesAndNewlines), notes: notes,
                                  workflow: workflow, labels: labels.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
                                  urls: urls.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        do {
            try model.enqueue(PendingAction(id: requestID, itemID: item?.id, revision: item?.revision, changes: changes))
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
