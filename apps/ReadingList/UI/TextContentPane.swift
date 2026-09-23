import SwiftUI

struct TextContentPane: View {
    @Bindable var model: LibraryModel
    let item: LibraryItem
    let scrollAnchor: Binding<String?>
    let scrollOffset: Binding<CGFloat>
    let close: () -> Void
    @State private var notesRequest: UUID?

    init(model: LibraryModel, item: LibraryItem, scrollAnchor: Binding<String?> = .constant(nil),
         scrollOffset: Binding<CGFloat> = .constant(0),
         close: @escaping () -> Void) {
        _model = Bindable(model)
        self.item = item
        self.scrollAnchor = scrollAnchor
        self.scrollOffset = scrollOffset
        self.close = close
    }

    var body: some View {
        VStack(spacing: 0) {
#if os(macOS)
            HStack {
                Button("Notes", systemImage: "note.text") {
                    notesRequest = UUID()
                    scrollAnchor.wrappedValue = "notes"
                }
                .accessibilityIdentifier("reader-notes-button")
                Spacer()
                ReaderDecisionControls(model: model, item: item, generation: model.accountGeneration, close: close)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(.bar)
            Divider()
#endif
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
#if os(macOS)
                    ReaderScrollOffset(position: scrollOffset)
                        .frame(height: 0).accessibilityHidden(true)
#endif
#if os(macOS)
                    Text(item.displayTitle).font(.system(size: 27, weight: .regular))
                        .accessibilityIdentifier("reader-title").id("heading")
#endif
                    Label("Text", systemImage: "text.bubble").font(.headline).foregroundStyle(.secondary)
                    Text(verbatim: item.textBody ?? "")
#if os(macOS)
                        .font(.system(size: 18)).textSelection(.enabled)
#else
                        .font(.title2).textSelection(.enabled)
#endif
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("text-content").id("content")
#if os(macOS)
                    if item.state == .unread {
                        ReaderDecisionControls(model: model, item: item, generation: model.accountGeneration,
                            close: close, endOnly: true)
                            .id("article-end")
                    }
#endif
                    Text(item.latestDate.formatted(date: .abbreviated, time: .shortened))
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text(model.isDemo ? "Synthetic text · saved on this device" : "Saved on this device · text sync is off")
                        .font(.caption).foregroundStyle(.secondary)
                    ItemNotesSection(model: model, item: item, expandRequest: notesRequest).id("notes")
                    if let error = model.errorMessage { Text(error).foregroundStyle(.red) }
                }.scrollTargetLayout().padding(28).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
            }
#if os(macOS)
            .scrollPosition(id: scrollAnchor)
            .accessibilityIdentifier("reader-pane")
#endif
#if os(iOS)
            Divider()
            ReaderDecisionControls(model: model, item: item, generation: model.accountGeneration, close: close)
                .padding(12).background(.regularMaterial)
#endif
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
