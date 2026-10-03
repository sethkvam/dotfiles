import SwiftUI
struct SyncStatusView: View {
    let model: InboxModel
    var body: some View {
        Section {
            if let error = model.storageFailure {
                Label(error, systemImage: "exclamationmark.triangle")
            } else {
                if model.isSyncing { ProgressView("Updating inbox") }
                if !model.notice.isEmpty { Text(model.notice).font(.callout) }
                if let date = model.state.lastRefresh {
                    Text("Updated \(date.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("No confirmed refresh yet").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
