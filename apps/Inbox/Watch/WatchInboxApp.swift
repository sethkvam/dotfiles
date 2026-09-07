import SwiftUI
@main struct WatchInboxApp: App {
    @State private var model = InboxModel.shared
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            WatchInboxView(model: model)
                .task(id: phase) {
                    model.start()
                    if phase == .active { await model.runForegroundRefresh() }
                }
        }
    }
}
