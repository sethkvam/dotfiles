import AppIntents
struct InboxShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenCaptureIntent(), phrases: ["Capture a thought in \(.applicationName)"],
                    shortTitle: "Capture", systemImageName: "plus.circle")
    }
}
