import SwiftUI
struct WatchItemView: View {
    let model: InboxModel
    let itemID: String
    private var item: InboxItem? { model.state.items.first { $0.id == itemID } }
    @State private var error = ""
    var body: some View {
        List {
            if let item {
            Text(item.title).font(.headline)
            Text(item.workflow.capitalized).font(.caption)
            Button(item.state == "done" ? "Done" : "Mark done", systemImage: "checkmark.circle") {
                do { try model.enqueue(PendingAction(itemID: item.id, revision: item.revision, changes: ItemChanges(state: "done"))) }
                catch { self.error = error.localizedDescription }
            }
            .disabled(item.state != "active" || model.state.pending.contains { $0.itemID == item.id })
            if let action = model.state.pending.first(where: { $0.itemID == item.id }) {
                Label(action.problem ?? "Waiting for Mac confirmation", systemImage: "clock")
                    .font(.footnote)
            }
            } else { Text("This item is no longer in the recent list. Refresh on iPhone for its current status.") }
            if !error.isEmpty { Text(error) }
        }
        .navigationTitle("Item")
    }
}
