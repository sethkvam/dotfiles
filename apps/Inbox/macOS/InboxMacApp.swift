import SwiftUI

@main struct InboxMacApp: App {
    @State private var model = InboxModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        Window("Inbox", id: "inbox") {
            InboxListView(model: model)
                .frame(minWidth: 520, minHeight: 480)
                .task(id: phase) {
                    model.start()
                    if phase == .active { await model.runForegroundRefresh() }
                }
        }
        .defaultSize(width: 760, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Capture a thought") { model.captureRequested = true }
                    .keyboardShortcut("n")
                    .disabled(model.storageFailure != nil)
            }
        }
    }
}
