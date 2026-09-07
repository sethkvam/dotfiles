import SwiftUI
struct WatchInboxView: View {
    @Bindable var model: InboxModel
    var body: some View {
        NavigationStack {
            List {
                Button("Capture", systemImage: "plus.circle.fill") { model.captureRequested = true }
                    .accessibilityIdentifier("capture")
                    .disabled(model.storageFailure != nil)
                if !model.state.pending.isEmpty {
                    NavigationLink("\(model.state.pending.count) queued") { PendingView(model: model) }
                }
                Section("Recent") {
                    ForEach(Array(model.state.items.filter { $0.state == "active" }.prefix(10))) { item in
                        NavigationLink { WatchItemView(model: model, itemID: item.id) } label: {
                            Text(item.title)
                        }
                    }
                    if model.state.items.isEmpty { Text("Capture a thought, or open Inbox on your iPhone to refresh.") }
                }
                SyncStatusView(model: model)
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.synchronize() } }
            }
            .navigationTitle("Inbox")
            .sheet(isPresented: $model.captureRequested) { WatchCaptureView(model: model) }
            .sensoryFeedback(.success, trigger: model.confirmationCount)
        }
    }
}
