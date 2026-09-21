import SwiftUI

struct SummaryTitleActions: View {
    @Bindable var model: LibraryModel
    let item: LibraryItem
    @State private var editing = false
    @State private var regenerating = false
    @State private var actionGeneration: UInt64?
    var body: some View {
        HStack {
            Button("Edit title", systemImage: "pencil") { actionGeneration = model.accountGeneration; editing = true }
                .accessibilityIdentifier("edit-title-button")
            Button("Regenerate title", systemImage: "arrow.clockwise") { actionGeneration = model.accountGeneration; regenerating = true }
                .accessibilityIdentifier("regenerate-title-button")
        }
        .buttonStyle(.bordered)
        .disabled(!model.canMutate || model.isBusy)
        .sheet(isPresented: $editing) { SummaryTitleEditor(model: model, item: item, generation: actionGeneration ?? model.accountGeneration) }
        .confirmationDialog("Regenerate this title on your Mac?", isPresented: $regenerating, titleVisibility: .visible) {
            Button("Regenerate title") {
                if let generation = actionGeneration { Task { await model.regenerateTitle(for: item, expectedGeneration: generation) } }
            }
        } message: {
            Text("Your current title stays visible until a new summary is ready. This uses your Mac's summary budget and requires a saved copy there.")
        }
        .onChange(of: model.accountGeneration) { _, _ in editing = false; regenerating = false; actionGeneration = nil }
    }
}
private struct SummaryTitleEditor: View {
    @Bindable var model: LibraryModel
    let item: LibraryItem
    @State private var generation: UInt64
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    init(model: LibraryModel, item: LibraryItem, generation: UInt64) {
        self.model = model; self.item = item; _generation = State(initialValue: generation)
        _text = State(initialValue: item.displayTitle)
    }
    var body: some View {
        NavigationStack {
            Form {
                TextField("List title", text: $text, axis: .vertical)
                    .accessibilityIdentifier("summary-title-field")
                Text("Your wording takes precedence over automatic summaries. The source title stays in the reader.")
                    .font(.footnote).foregroundStyle(.secondary)
                if let error = model.errorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Edit title")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { if await model.saveTitle(text, for: item, expectedGeneration: generation) { dismiss() } }
                    }
                    .disabled(!SummaryTitle.validText(text) || model.isBusy || generation != model.accountGeneration)
                    .accessibilityIdentifier("save-summary-title-button")
                }
            }
        }
        #if os(macOS)
        .frame(width: 480, height: 260)
        #endif
    }
}

#if os(macOS)
struct SummarySettingsView: View {
    @Bindable var model: LibraryModel
    @State private var selectedModel = "gpt-5.6-luna"
    @State private var budget = "1.00"
    @State private var key = ""
    @State private var loaded = false
    @State private var notice: String?
    var body: some View {
        Form {
            if let usage = model.summaryUsage {
                Section("Generation on this Mac") {
                    Text(usage.status).accessibilityIdentifier("summary-status")
                    Picker("Model", selection: $selectedModel) {
                        ForEach(SummaryRate.supported, id: \.model) { rate in Text(rate.label).tag(rate.model) }
                    }.accessibilityIdentifier("summary-model-picker")
                    if let rate = SummaryRate.supported.first(where: { $0.model == selectedModel }) {
                        Text("Per million tokens: cached input $\(Double(rate.cached) / 1000, specifier: "%.2f"), cache writes $\(Double(rate.cacheWrite) / 1000, specifier: "%.2f"). Standard processing; reasoning off.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    TextField("Monthly budget (USD)", text: $budget).accessibilityIdentifier("summary-budget-field")
                    HStack {
                        Button("Save model and budget") { Task { await save(usage.settings) } }
                            .disabled(parsedBudget == nil || model.isBusy)
                            .accessibilityIdentifier("save-summary-settings-button")
                        Button(usage.settings.enabled ? "Pause summaries" : "Resume summaries") {
                            var settings = usage.settings; settings.enabled.toggle()
                            Task { _ = await model.configureSummaries(settings) }
                        }.accessibilityIdentifier("pause-summaries-button")
                    }
                    Text("Model changes apply to future requests. Existing titles and in-flight prices stay fixed. A zero budget pauses generation.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Retry failed titles") { Task { await model.retrySummaryTitles() } }
                        .disabled(model.isBusy || !model.canMutate || !usage.settings.enabled || !usage.credentialConfigured)
                        .accessibilityIdentifier("retry-summary-titles-button")
                    Text("After fixing an API error, retry to resume saved titles. Earlier uncertain charges keep their reservations.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("OpenAI API key") {
                    Text(usage.credentialConfigured ? "Key configured in this Mac's Keychain" : "No API key configured")
                    SecureField("API key", text: $key).accessibilityIdentifier("summary-key-field")
                    HStack {
                        Button("Save API key") {
                            let value = key; key = ""
                            Task { if await model.saveSummaryKey(value) { notice = "API key saved." } }
                        }.disabled(key.isEmpty || model.isBusy)
                        Button("Remove API key", role: .destructive) { Task { await model.removeSummaryKey() } }
                            .disabled(!usage.credentialConfigured || model.isBusy)
                    }
                    Text("Requires a funded API project. Only retrieved public source text is sent to OpenAI. Private texts and notes stay local. Responses are not saved for later retrieval; provider retention policies still apply.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                SummaryUsageSection(usage: usage)
                if let message = model.errorMessage { Text(message).foregroundStyle(.red) }
                if let notice { Text(notice).foregroundStyle(.secondary) }
            } else {
                Text("Summary settings are unavailable while the Mac service connects. Reading remains available.")
            }
        }
        .formStyle(.grouped)
        .task { await model.refresh(); loadOnce() }
        .onChange(of: model.summaryUsage != nil) { _, _ in loadOnce() }
        .onDisappear { key = "" }
    }
    private var parsedBudget: Int64? {
        guard budget.range(of: #"^[0-9]+(?:\.[0-9]{1,9})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: budget, locale: Locale(identifier: "en_US_POSIX")), value >= 0, value <= 1_000_000 else { return nil }
        return NSDecimalNumber(decimal: value * 1_000_000_000).int64Value
    }
    private func loadOnce() {
        guard !loaded, let settings = model.summaryUsage?.settings else { return }
        selectedModel = settings.model
        budget = NSDecimalNumber(value: settings.budgetNanodollars).dividing(by: NSDecimalNumber(value: 1_000_000_000)).stringValue
        loaded = true
    }
    private func save(_ previous: SummarySettings) async {
        guard let amount = parsedBudget else { return }
        var settings = previous; settings.model = selectedModel; settings.budgetNanodollars = amount
        if await model.configureSummaries(settings) { notice = "Model and budget saved." }
    }
}
private struct SummaryUsageSection: View {
    let usage: SummaryUsage
    var body: some View {
        Section("Later usage · this Mac") {
            SummaryMetricRow(label: "Estimated this month", value: dollars(usage.current.cost))
            SummaryMetricRow(label: "Reserved (including unresolved)", value: dollars(usage.reserved))
            SummaryMetricRow(label: "Remaining budget", value: dollars(usage.remaining))
            SummaryMetricRow(label: "Next reset", value: usage.resetDate.formatted(date: .abbreviated, time: .shortened))
            SummaryTokenRows(totals: usage.current)
            if usage.current.unresolved > 0 || usage.carriedReservation > 0 {
                Text("Unresolved usage retains its reservation, including across restarts and month boundaries. It is not counted as zero cost.")
                    .foregroundStyle(.orange)
            }
            DisclosureGroup("Per-model breakdown") {
                ForEach(usage.models) { totals in
                    VStack(alignment: .leading) {
                        Text(totals.id).font(.headline)
                        Text("Estimated \(dollars(totals.cost)) · reserved \(dollars(totals.reserved))")
                        SummaryTokenRows(totals: totals)
                    }
                }
            }
            DisclosureGroup("Prior months") {
                ForEach(usage.previous) { totals in
                    VStack(alignment: .leading) {
                        Text(totals.id).font(.headline)
                        Text("Estimated \(dollars(totals.cost)) · unresolved reserve \(dollars(totals.reserved))")
                        SummaryTokenRows(totals: totals)
                    }
                }
            }
            Text("Estimates cover Later requests on this Mac, not OpenAI account-wide billing. Rates are versioned; provider price changes may affect actual bills.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private func dollars(_ amount: Int64) -> String { String(format: "$%.6f", Double(amount) / 1_000_000_000) }
}
private struct SummaryMetricRow: View {
    let label: String
    let value: String
    var body: some View {
        LabeledContent(label, value: value)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(value)
    }
}
private struct SummaryTokenRows: View {
    let totals: SummaryTotals
    var body: some View {
        SummaryMetricRow(label: "Successful summaries / failed attempts", value: "\(totals.successes) / \(totals.failures)")
        Text("Tokens: \(totals.input) input · \(totals.cached) cached · \(totals.cacheWrite) cache writes · \(totals.output) output")
            .font(.caption).foregroundStyle(.secondary)
    }
}
#endif
