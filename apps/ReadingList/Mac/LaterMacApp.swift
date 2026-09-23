import SwiftUI
@main struct LaterMacApp: App {
    @State private var model = LibraryModel()
    var body: some Scene {
        WindowGroup("Later") {
            LibraryRootView(model: model)
                .frame(minWidth: 680, minHeight: 460)
                .tint(Color("ReadingAccent"))
                .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("--ui-light") ? .light : nil)
        }
            .defaultSize(width: 1100, height: 720)
        Settings {
            TabView {
                SummarySettingsView(model: model)
                    .tabItem { Label("Summaries", systemImage: "text.alignleft") }
            }
            .frame(width: 660, height: 700)
        }
    }
}
