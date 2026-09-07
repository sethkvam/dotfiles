import SwiftUI
struct ConnectionView: View {
    let model: InboxModel
    @Environment(\.dismiss) private var dismiss
    @State private var origin = ""
    @State private var error = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("Mac inbox address") {
                    TextField("https://your-mac.your-tailnet.ts.net", text: $origin)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    Text("Use the same HTTPS origin as the browser app. Connect this iPhone to your Tailscale network. Your Mac must be awake and running the inbox service.")
                        .font(.footnote)
                }
                Section("Apple Watch") {
                    Text("The watch sends queued actions through this iPhone. Open both apps to refresh promptly; background delivery may take longer.")
                }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Connection")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Connect") {
                        do { try model.setOrigin(origin); Task { await model.synchronize() }; dismiss() }
                        catch { self.error = error.localizedDescription }
                    }
                }
            }
            .task { origin = model.state.origin }
        }
    }
}
