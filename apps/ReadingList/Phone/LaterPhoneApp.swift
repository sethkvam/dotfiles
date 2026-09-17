import SwiftUI
@main struct LaterPhoneApp: App {
    @State private var model = LibraryModel()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup { LibraryRootView(model: model).tint(Color("ReadingAccent"))
            .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await model.refresh() } } }
        }
    }
}
