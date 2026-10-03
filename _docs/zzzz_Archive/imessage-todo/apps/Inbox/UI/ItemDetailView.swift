import SwiftUI

struct ItemDetailView: View {
    let model: InboxModel
    let itemID: String
    @State private var editingItem: InboxItem?
    @State private var error = ""
    private var item: InboxItem? { model.state.items.first { $0.id == itemID } }
    var body: some View {
        Group {
            if let item {
                List {
                    Section { Text(item.title).font(.title2.bold()); Text(item.workflow.capitalized) }
                    if !item.notes.isEmpty { Section("Notes") { Text(item.notes).textSelection(.enabled) } }
                    if !item.labels.isEmpty { Section("Labels") { Text(item.labels.joined(separator: ", ")) } }
                    ItemLinksView(urls: item.urls, title: item.title, notes: item.notes)
                    Section("Status") {
                        Text(item.state.capitalized)
                        if item.state != "promoted" {
                            Button(item.state == "done" ? "Reopen" : "Mark done", systemImage: "checkmark.circle") {
                                changeState(item, state: item.state == "done" ? "active" : "done")
                            }
                            .disabled(model.state.pending.contains { $0.itemID == itemID })
                            Button(item.state == "archived" ? "Restore to active" : "Archive", systemImage: "archivebox") {
                                changeState(item, state: item.state == "archived" ? "active" : "archived")
                            }
                            .disabled(model.state.pending.contains { $0.itemID == itemID })
                        }
                        if !error.isEmpty { Text(error).foregroundStyle(.red) }
                    }
                    if model.state.pending.contains(where: { $0.itemID == itemID }) {
                        NavigationLink("View queued change") { PendingView(model: model) }
                    }
                }
                .toolbar { Button("Edit") { editingItem = item }.disabled(model.state.pending.contains { $0.itemID == itemID }) }
                .sheet(item: $editingItem) { snapshot in ItemEditorView(model: model, item: snapshot) }
            } else { ContentUnavailableView("Item unavailable", systemImage: "tray") }
        }
        .navigationTitle("Item")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
    private func changeState(_ item: InboxItem, state: String) {
        do { try model.enqueue(PendingAction(itemID: item.id, revision: item.revision, changes: ItemChanges(state: state))) }
        catch { self.error = error.localizedDescription }
    }
}
