import SwiftUI

struct TextContentPane: View {
    @Bindable var model: LibraryModel
    let item: LibraryItem
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Label("Text", systemImage: "text.bubble").font(.headline).foregroundStyle(.secondary)
                    Text(verbatim: item.textBody ?? "")
                        .font(.title2).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("text-content")
                    Text(item.latestDate.formatted(date: .abbreviated, time: .shortened))
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text(model.isDemo ? "Synthetic text · saved on this device" : "Saved on this device · text sync is off")
                        .font(.caption).foregroundStyle(.secondary)
                    ItemNotesSection(model: model, item: item)
                    if let error = model.errorMessage { Text(error).foregroundStyle(.red) }
                }.padding(28).frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity)
            }
            Divider()
            ReaderDecisionControls(model: model, item: item, generation: model.accountGeneration, close: close)
                .padding(12).background(.regularMaterial)
        }
        .navigationTitle("Text")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Close") { close() }.accessibilityLabel("Close text")
            }
        }
#endif
        .onAppear { model.clearContent() }
    }
}
