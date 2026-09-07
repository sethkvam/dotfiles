import AppIntents

/// Opens the native capture form. Saving remains an explicit in-app action.
struct OpenCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Capture a thought"
    static let description = IntentDescription("Open Inbox’s capture form.")
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult {
        await MainActor.run { InboxModel.shared.captureRequested = true }
        return .result()
    }
}
