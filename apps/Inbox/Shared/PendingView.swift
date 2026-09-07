import SwiftUI
struct PendingView: View {
    let model: InboxModel
    @State private var discarding: UUID?
    @State private var showDiscard = false
    @State private var error = ""
    var body: some View {
        List {
            Section {
                Text("These actions are stored on this device. They are saved to the inbox only after the Mac confirms them.")
                Button("Retry delivery", systemImage: "arrow.clockwise") { Task { await model.retry() } }
            }
            ForEach(model.state.pending) { action in
                Section {
                    Text(action.changes.title ?? "Update item").font(.headline)
                    if let notes = action.changes.notes, !notes.isEmpty { Text(notes) }
                    if let workflow = action.changes.workflow { Text(workflow.capitalized) }
                    if let state = action.changes.state { Text("Set status to \(state)") }
                    if let labels = action.changes.labels, !labels.isEmpty { Text(labels.joined(separator: ", ")) }
                    if let urls = action.changes.urls, !urls.isEmpty { Text(urls.joined(separator: "\n")) }
                    if let problem = action.problem {
                        Label(problem, systemImage: "exclamationmark.triangle")
                        #if os(iOS)
                        if let id = action.itemID {
                            NavigationLink("Review latest item") { ItemDetailView(model: model, itemID: id) }
                        }
                        #endif
                        Button("Discard rejected action", role: .destructive) { discarding = action.id; showDiscard = true }
                    } else { Label("Waiting for confirmation", systemImage: "clock") }
                }
            }
            if !error.isEmpty { Text(error) }
        }
        .navigationTitle("Queued")
        #if os(iOS)
        .textSelection(.enabled)
        #endif
        .confirmationDialog("Discard this rejected action? This removes its draft from this device.", isPresented: $showDiscard) {
            Button("Discard", role: .destructive) {
                if let id = discarding { do { try model.removeRejected(id) } catch { self.error = error.localizedDescription } }
                discarding = nil
            }
        }
    }
}
