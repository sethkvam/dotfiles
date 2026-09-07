import SwiftUI
@main struct WatchInboxApp: App {
    @State private var model = InboxModel.shared
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            WatchInboxView(model: model)
                .task { model.start() }
                .onChange(of: phase) { _, value in if value == .active { Task { await model.synchronize() } } }
        }
    }
}
