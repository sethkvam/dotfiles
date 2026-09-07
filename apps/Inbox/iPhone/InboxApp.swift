import SwiftUI

@main struct InboxApp: App {
    @State private var model = InboxModel.shared
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            InboxListView(model: model)
                .task(id: phase) {
                    model.start()
                    if phase == .active { await model.runForegroundRefresh() }
                }
        }
    }
}
