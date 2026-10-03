import SwiftUI

struct InboxListView: View {
    @Bindable var model: InboxModel
    @State private var search = ""
    @State private var workflow = ""
    @State private var state = "active"
    @State private var showConnection = false
    @State private var presentedReview: ReviewSession?
    @State private var review: ReviewSession?

    private var items: [InboxItem] {
        model.state.items.filter {
            (state == "all" || $0.state == state) && (workflow.isEmpty || $0.workflow == workflow) &&
            (search.isEmpty || ([$0.title, $0.notes] + $0.urls).joined(separator: " ").localizedStandardContains(search))
        }
    }
    var body: some View {
        NavigationStack {
            List {
                if search.isEmpty {
                    SyncStatusView(model: model)
                    Section {
                        Button("Review 10", systemImage: "rectangle.stack") {
                            Task {
                                if review == nil { await startReview() }
                                presentedReview = review
                            }
                        }.disabled(model.storageFailure != nil || model.isSyncing)
                            .accessibilityIdentifier("reviewStart")
                        Picker("Workflow", selection: $workflow) {
                            Text("All workflows").tag("")
                            Text("Inbox").tag("inbox")
                            Text("Explore").tag("explore")
                            Text("Implement").tag("implement")
                        }
                        Picker("Show", selection: $state) {
                            Text("Active").tag("active"); Text("Done").tag("done")
                            Text("Archived").tag("archived"); Text("Promoted").tag("promoted"); Text("All items").tag("all")
                        }
                    }
                    if !model.state.pending.isEmpty {
                        NavigationLink { PendingView(model: model) } label: {
                            Label("^[\(model.state.pending.count) queued action](inflect: true)", systemImage: "clock")
                        }
                    }
                }
                Section {
                    ForEach(items) { item in
                        NavigationLink { ItemDetailView(model: model, itemID: item.id) } label: {
                            ItemRow(title: item.title, workflow: item.workflow, state: item.state)
                        }
                    }
                    if items.isEmpty {
                        ContentUnavailableView(search.isEmpty ? "No items in this view" : "No matching items",
                                               systemImage: search.isEmpty ? "tray" : "magnifyingglass",
                                               description: Text("Capture a thought now, or refresh from your Mac to load existing items."))
                    }
                }
            }
            .navigationTitle("Inbox")
            .searchable(text: $search, prompt: "Search titles, notes, and links")
            .refreshable { await model.synchronize() }
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) {
                    Button("Connection", systemImage: "network") { showConnection = true }
                }
                #else
                ToolbarItem(placement: .automatic) {
                    Button("Connection", systemImage: "network") { showConnection = true }
                }
                #endif
                ToolbarItem(placement: .primaryAction) {
                    Button("Capture", systemImage: "plus") { model.captureRequested = true }
                        .accessibilityIdentifier("capture")
                        .disabled(model.storageFailure != nil)
                }
            }
            .sheet(isPresented: $model.captureRequested) {
                ItemEditorView(model: model, item: nil)
            }
            .sheet(isPresented: $showConnection) {
                ConnectionView(model: model)
            }
            .sheet(item: $presentedReview) { session in
                ReviewView(model: model, session: session, restart: startReview)
            }
            .sensoryFeedback(.success, trigger: model.confirmationCount)
        }
    }
    private func startReview() async {
        guard review?.hasPending != true else { return }
        await model.synchronize()
        review = ReviewSession(items: model.state.items)
        if presentedReview != nil { presentedReview = review }
    }
}
