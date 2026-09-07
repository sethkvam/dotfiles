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
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                        .autocorrectionDisabled()
                    #if os(iOS)
                    Text("Use the same HTTPS origin as the browser app. Connect this iPhone to your Tailscale network. Your Mac must be awake and running the inbox service.")
                        .font(.footnote)
                    #else
                    Text("Use the same HTTPS origin as the browser app. The inbox service must be running and reachable from this Mac.")
                        .font(.footnote)
                    #endif
                }
                Section("Apple Watch") {
                    #if os(iOS)
                    Text("The watch sends queued actions through this iPhone. Open both apps to refresh promptly; background delivery may take longer.")
                    #else
                    Text("Apple Watch actions are delivered through the paired iPhone. Open the iPhone app to refresh promptly; background delivery may take longer.")
                    #endif
                }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            }
            #if os(macOS)
            .formStyle(.grouped)
            #endif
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
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 300)
        #endif
    }
}
