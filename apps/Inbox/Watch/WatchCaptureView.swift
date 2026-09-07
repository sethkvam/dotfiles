import SwiftUI
struct WatchCaptureView: View {
    let model: InboxModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var workflow = "inbox"
    @State private var error = ""
    @State private var requestID = UUID()
    var body: some View {
        NavigationStack {
            Form {
                TextField("Your thought", text: $title).accessibilityIdentifier("draftTitle")
                Picker("Workflow", selection: $workflow) {
                    Text("Inbox").tag("inbox"); Text("Explore").tag("explore"); Text("Implement").tag("implement")
                }
                Button("Save") {
                    do {
                        try model.enqueue(PendingAction(id: requestID, changes: ItemChanges(title: title, notes: "", workflow: workflow, labels: [], urls: [])))
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("saveDraft")
                Text("Kept here until the Mac confirms.").font(.footnote)
                if !error.isEmpty { Text(error) }
            }
            .navigationTitle("Capture")
        }
    }
}
