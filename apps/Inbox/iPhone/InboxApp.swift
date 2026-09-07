import SwiftUI

@main struct InboxApp: App {
    @State private var model = InboxModel.shared
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            InboxListView(model: model)
                .task { model.start(); await model.synchronize() }
                .onChange(of: phase) { _, phase in
                    if phase == .active { Task { await model.synchronize() } }
                }
        }
    }
}
