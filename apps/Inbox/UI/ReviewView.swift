import SwiftUI

struct ReviewView: View {
    let model: InboxModel
    let session: ReviewSession
    let restart: () async -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ReviewProgress(session: session)
                if session.needsRefresh {
                    Section {
                        Text("Refresh from the Mac to load capture dates before starting oldest-first review.")
                        Button("Refresh review") { Task { await restart() } }
                    }
                } else if let item = session.current {
                    ReviewItemContent(title: item.title, notes: item.notes, labels: item.labels,
                                      workflow: item.workflow, state: item.state)
                    ItemLinksView(urls: item.urls, title: item.title, notes: item.notes)
                    ReviewActions(model: model, session: session, item: item, submit: submit)
                } else {
                    Section {
                        Text(session.complete ? (session.ids.isEmpty ? "Your inbox is clear" : "Review complete") : "End of this queue")
                            .font(.headline)
                        if !session.complete {
                            Button("Return to remaining items") { session.remaining() }
                        }
                        Button("Start a new review") { Task { await restart() } }.disabled(session.hasPending)
                    }
                }
                Section {
                    HStack {
                        Button("Previous") { session.move(-1) }.disabled(session.position == 0)
                            .keyboardShortcut(.leftArrow, modifiers: [])
                        Spacer()
                        Button("Next") { session.move(1) }.disabled(session.position >= session.ids.count - 1)
                            .keyboardShortcut(.rightArrow, modifiers: [])
                    }.buttonStyle(.bordered)
                    if let undo = session.undo {
                        Button("Undo: \(undo.title)") { submit(session.beginUndo()) }
                            .disabled(undo.blocked || session.isPending(undo.itemID)
                                      || model.state.pending.contains { $0.itemID == undo.itemID })
                            .keyboardShortcut("u", modifiers: [])
                            .accessibilityIdentifier("reviewUndo")
                    }
                }
                if session.hasPending || model.state.pending.contains(where: { session.ids.contains($0.itemID ?? "") }) {
                    Section("Queued changes") {
                        Text("Review advances only after the Mac confirms a saved change.")
                        Button("Retry delivery") { Task { await model.retry() } }.disabled(model.isSyncing)
                        NavigationLink("Resolve queued changes") { PendingView(model: model) }
                        Text(model.notice).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Review 10")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close review") { dismiss() } } }
            .onChange(of: model.state.receipts) { _, _ in session.reconcile(model.state) }
            .onChange(of: model.state.rejections) { _, _ in session.reconcile(model.state) }
            .onAppear { session.reconcile(model.state) }
        }
        #if os(macOS)
        .frame(minWidth: 640, minHeight: 560)
        #endif
    }

    private func submit(_ action: PendingAction?) {
        guard let action else { return }
        do { try model.enqueue(action) }
        catch { session.submissionFailed(action.id, message: error.localizedDescription) }
    }
}

private struct ReviewProgress: View {
    let session: ReviewSession
    var body: some View {
        Section {
            Text("\(session.results.count) of \(session.ids.count) reviewed · \(session.savedCount) saved · \(session.skippedCount) skipped")
                .accessibilityIdentifier("reviewProgress")
            ProgressView(value: Double(session.results.count), total: Double(max(1, session.ids.count)))
                .accessibilityLabel("Review progress")
            if !session.message.isEmpty {
                Text(session.message).foregroundStyle(session.hasError ? Color.red : Color.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
    }
}

private struct ReviewItemContent: View {
    let title: String
    let notes: String
    let labels: [String]
    let workflow: String
    let state: String
    var body: some View {
        Section {
            Text(title).font(.title2.bold()).textSelection(.enabled).accessibilityIdentifier("reviewItemTitle")
            Text("\(workflow) · \(state)").font(.subheadline).foregroundStyle(.secondary)
            if !notes.isEmpty { Text(notes).textSelection(.enabled) }
            if !labels.isEmpty { Text(labels.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

private struct ReviewActions: View {
    let model: InboxModel
    let session: ReviewSession
    let item: InboxItem
    let submit: (PendingAction?) -> Void
    private var waiting: Bool { session.isPending(item.id) || model.state.pending.contains { $0.itemID == item.id } }
    var body: some View {
        Section {
            Button("Explore") { submit(session.begin(item.id, outcome: .explore)) }
                .disabled(waiting || session.reloadRequired.contains(item.id) || item.state != "active" || item.workflow == "explore")
                .keyboardShortcut("e", modifiers: []).accessibilityIdentifier("reviewExplore")
            Button("Implement") { submit(session.begin(item.id, outcome: .implement)) }
                .disabled(waiting || session.reloadRequired.contains(item.id) || item.state != "active" || item.workflow == "implement")
                .keyboardShortcut("i", modifiers: [])
            Button("Archive") { submit(session.begin(item.id, outcome: .archive)) }
                .disabled(waiting || session.reloadRequired.contains(item.id) || item.state != "active")
                .keyboardShortcut("a", modifiers: [])
            Button("Skip") { session.skip(item.id) }.disabled(waiting)
                .keyboardShortcut("s", modifiers: []).accessibilityIdentifier("reviewSkip")
            if session.reloadRequired.contains(item.id) {
                Button("Reload saved item") {
                    Task { await model.synchronize(); session.reload(model.state.items) }
                }.disabled(model.isSyncing)
            }
        } footer: {
            Text("Implement classifies the item. It does not launch an agent or publish anything.")
        }
    }
}
