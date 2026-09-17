import SwiftUI
@main struct LaterMacApp: App {
    @State private var model = LibraryModel()
    var body: some Scene {
        WindowGroup("Later") { LibraryRootView(model: model).frame(minWidth: 1000, minHeight: 560).tint(Color("ReadingAccent")) }
            .defaultSize(width: 1100, height: 720)
    }
}
