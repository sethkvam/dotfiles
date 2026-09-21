#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct CategoryDragPayload: Codable {
    static let contentType = UTType(exportedAs: "com.sethkvam.Later.category-item", conformingTo: .data)
    static let type = contentType.identifier
    let session: String
    let generation: UInt64
    let itemID: String
}

struct CategoryDropTarget: ViewModifier {
    let model: LibraryModel
    let category: Category
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var targeted = false
    @State private var succeeded = false
    @State private var scrollAnchor = NSView()

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.primary.opacity(targeted ? 0.10 : 0))
                    .overlay {
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(Color.primary.opacity(targeted ? (contrast == .increased ? 1 : 0.55) : 0),
                                          lineWidth: contrast == .increased ? 2 : 1)
                    }
            }
            .overlay(alignment: .trailing) {
                if succeeded {
                    Image(systemName: "checkmark.circle.fill")
                        .background(.regularMaterial, in: Circle())
                        .accessibilityLabel("Category assigned")
                        .allowsHitTesting(false)
                }
            }
            .background(ScrollAnchor(view: scrollAnchor))
            .onDrop(of: [CategoryDragPayload.contentType], delegate: Destination(
                enabled: model.canMutate && !model.isBusy,
                targeted: $targeted, scrollAnchor: scrollAnchor, assign: assign))
            .padding(.horizontal, -16)
            .onChange(of: model.categoryDragActive) { _, active in
                if !active { targeted = false }
            }
    }

    private func assign(_ provider: NSItemProvider) {
        model.endCategoryDrag()
        // Start loading inside performDrop's synchronous scope, as required by SwiftUI.
        provider.loadDataRepresentation(forTypeIdentifier: CategoryDragPayload.type) { data, _ in
            guard let data, let payload = try? JSONDecoder().decode(CategoryDragPayload.self, from: data) else { return }
            Task { @MainActor in
                guard payload.session == model.dragSessionID, payload.generation == model.accountGeneration,
                      let item = model.items.first(where: { $0.id == payload.itemID && !$0.isText }) else { return }
                if await model.assignCategory(category, to: item, assigned: true, expectedGeneration: payload.generation) {
                    succeeded = true
                    if let window = NSApp.mainWindow {
                        NSAccessibility.post(element: window, notification: .announcementRequested,
                            userInfo: [.announcement: "Added to \(category.name)", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
                    }
                    try? await Task.sleep(for: .seconds(1.5))
                    succeeded = false
                }
            }
        }
    }

    private struct Destination: DropDelegate {
        let enabled: Bool
        @Binding var targeted: Bool
        let scrollAnchor: NSView
        let assign: (NSItemProvider) -> Void
        func validateDrop(info: DropInfo) -> Bool {
            return enabled && info.hasItemsConforming(to: [CategoryDragPayload.contentType])
        }
        func dropEntered(info: DropInfo) { targeted = validateDrop(info: info) }
        func dropExited(info: DropInfo) { targeted = false }
        func dropUpdated(info: DropInfo) -> DropProposal? {
            if let event = NSApp.currentEvent { scrollAnchor.enclosingScrollView?.contentView.autoscroll(with: event) }
            return DropProposal(operation: validateDrop(info: info) ? .copy : .forbidden)
        }
        func performDrop(info: DropInfo) -> Bool {
            targeted = false
            guard validateDrop(info: info) else { return false }
            // Item providers are available only here, never during hover validation.
            let providers = info.itemProviders(for: [CategoryDragPayload.contentType])
            guard providers.count == 1, let provider = providers.first else { return false }
            assign(provider)
            return true
        }
    }

    private struct ScrollAnchor: NSViewRepresentable {
        let view: NSView
        func makeNSView(context: Context) -> NSView { view }
        func updateNSView(_ nsView: NSView, context: Context) {}
    }
}
#endif
