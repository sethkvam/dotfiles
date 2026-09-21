import Foundation

/// Safe categories only: provider messages can echo credentials or source text.
public struct SummaryFailure: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case authentication, permission, model, request, billing, rateLimit, server, connection }
    public var kind: Kind
    public var status: Int?
    public var parameter: String?
    public var rejectedBeforeGeneration = false
    public var message: String {
        let reason: String
        switch kind {
        case .authentication: reason = "OpenAI rejected the API key. Check the key and its project."
        case .permission: reason = "The API key lacks permission. Enable Responses Write and Model capabilities Request."
        case .model: reason = "The selected model is unavailable to this API project. Check model access or choose another model."
        case .request: reason = "OpenAI rejected the request" + (parameter.map { " (\($0))" } ?? "") + ". Check model and project compatibility."
        case .billing: reason = "OpenAI billing or a project limit blocks requests. Check the API project's credits and limits."
        case .rateLimit: reason = "OpenAI rate-limited requests. Wait before retrying."
        case .server: reason = "OpenAI could not complete the request. Retry later."
        case .connection: reason = "The request could not be confirmed. Check the connection; its reservation is retained."
        }
        return "Summaries stopped · " + reason + (status.map { " HTTP \($0)." } ?? "")
    }
}

public struct SummarySettings: Codable, Equatable, Sendable {
    public var model = "gpt-5.6-luna"
    public var budgetNanodollars: Int64 = 1_000_000_000
    public var enabled = true
    public init() {}
    public func validate() throws {
        guard SummaryRate.supported.contains(where: { $0.model == model }), (0...1_000_000_000_000_000).contains(budgetNanodollars) else {
            throw SummaryError.invalidSettings
        }
    }
}
public struct SummaryRate: Codable, Equatable, Sendable {
    public var model: String
    public var version = "openai-standard-2026-09-20"
    // Integer nanodollars per token avoid rounding away repeated small charges.
    public var input: Int64
    public var cached: Int64
    public var cacheWrite: Int64
    public var output: Int64
    public static let supported: [Self] = [
        Self(model: "gpt-5.6-luna", input: 200, cached: 20, cacheWrite: 250, output: 1200),
        Self(model: "gpt-5.6-terra", input: 2000, cached: 200, cacheWrite: 2500, output: 12000),
        Self(model: "gpt-5.6-sol", input: 4000, cached: 400, cacheWrite: 5000, output: 20000)
    ]
    public var label: String { "\(model) · $\(Double(input) / 1000) in / $\(Double(output) / 1000) out per 1M" }
    public func price(_ usage: SummaryTokens) -> Int64? {
        guard usage.valid else { return nil }
        return (usage.input - usage.cached - usage.cacheWrite) * input + usage.cached * cached + usage.cacheWrite * cacheWrite + usage.output * output
    }
}
public struct SummaryTokens: Codable, Equatable, Sendable {
    public var input: Int64
    public var cached: Int64
    public var cacheWrite: Int64
    public var output: Int64
    public var valid: Bool {
        [input, cached, cacheWrite, output].allSatisfy { (0...1_000_000).contains($0) } && cached + cacheWrite <= input
    }
}
public enum SummaryOutcome: String, Codable, Sendable { case reserved, success, failed, discarded, uncertain }
public struct SummaryAttempt: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var startedAt: Date
    public var month: String
    public var rate: SummaryRate
    public var reservation: Int64
    public var outcome: SummaryOutcome = .reserved
    public var tokens: SummaryTokens?
    public var cost: Int64?
    public var responseID: String?
    public var failure: SummaryFailure?
    public var unresolved: Bool { cost == nil }
}
public struct SummaryLedgerState: Codable, Equatable, Sendable {
    public var settings = SummarySettings()
    public var attempts: [SummaryAttempt] = []
    public var failure: SummaryFailure?
    public init() {}
}
public struct SummaryTotals: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var cost: Int64 = 0
    public var reserved: Int64 = 0
    public var successes = 0
    public var failures = 0
    public var unresolved = 0
    public var input: Int64 = 0
    public var cached: Int64 = 0
    public var cacheWrite: Int64 = 0
    public var output: Int64 = 0
    public init(id: String, attempts: [SummaryAttempt]) {
        self.id = id
        for attempt in attempts {
            cost += attempt.cost ?? 0
            if attempt.unresolved { reserved += attempt.reservation; unresolved += 1 }
            if attempt.outcome == .success { successes += 1 }
            if attempt.outcome == .failed || attempt.outcome == .uncertain { failures += 1 }
            input += attempt.tokens?.input ?? 0; cached += attempt.tokens?.cached ?? 0
            cacheWrite += attempt.tokens?.cacheWrite ?? 0; output += attempt.tokens?.output ?? 0
        }
    }
}
public struct SummaryUsage: Codable, Equatable, Sendable {
    public var settings: SummarySettings
    public var current: SummaryTotals
    public var models: [SummaryTotals]
    public var previous: [SummaryTotals]
    public var carriedReservation: Int64
    public var resetDate: Date
    public var credentialConfigured: Bool = false
    public var status = "Set up an API key to generate summaries"
    public var reserved: Int64 { current.reserved + carriedReservation }
    public var remaining: Int64 { max(0, settings.budgetNanodollars - current.cost - reserved) }
}
public enum SummaryError: Error, LocalizedError {
    case invalidSettings, budget, credential, malformed, unavailable, network, ledger
    public var errorDescription: String? {
        switch self {
        case .invalidSettings: return "Choose a supported model and a budget from $0 to $1,000,000."
        case .budget: return "Summaries paused · monthly budget is reserved or spent."
        case .credential: return "The API key could not be saved or read from this Mac's Keychain."
        case .malformed: return "The provider did not return a usable title."
        case .unavailable: return "Summary unavailable · not enough readable public content."
        case .network: return "The summary request could not be confirmed. Its reservation is retained."
        case .ledger: return "Summary accounting needs attention. Unresolved reservations are retained."
        }
    }
}
/// Reuses Later's WAL/FULL transaction envelope, in one machine-local database.
/// This database is never passed to CloudKit and contains no source identifiers.
public final class SummaryLedger: @unchecked Sendable {
    private let store: LibraryStore
    public init(url: URL) throws { store = try LibraryStore(url: url, accountID: "later-summary-accounting") }
    public func state() throws -> SummaryLedgerState { try store.snapshot().summaryLedger ?? SummaryLedgerState() }
    public func configure(_ settings: SummarySettings) throws {
        try settings.validate()
        try store.transaction { state in
            var ledger = state.summaryLedger ?? SummaryLedgerState(); ledger.settings = settings; state.summaryLedger = ledger
        }
    }
    public static func month(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.era, .year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }
    public func usage(now: Date = Date(), calendar: Calendar = .current) throws -> SummaryUsage {
        Self.usage(try state(), now: now, calendar: calendar)
    }
    private static func usage(_ state: SummaryLedgerState, now: Date, calendar: Calendar) -> SummaryUsage {
        let month = month(now, calendar: calendar)
        let current = state.attempts.filter { $0.month == month }
        let older = state.attempts.filter { $0.month != month }
        return SummaryUsage(settings: state.settings, current: SummaryTotals(id: month, attempts: current),
            models: Dictionary(grouping: current, by: { $0.rate.model }).map { SummaryTotals(id: $0.key, attempts: $0.value) }.sorted { $0.id < $1.id },
            previous: Dictionary(grouping: older, by: \.month).map { SummaryTotals(id: $0.key, attempts: $0.value) }.sorted { $0.id > $1.id },
            carriedReservation: older.filter(\.unresolved).reduce(0) { $0 + $1.reservation },
            resetDate: calendar.dateInterval(of: .month, for: now)?.end ?? now)
    }
    public func reserve(id: String, rate: SummaryRate, inputBound: Int, outputBound: Int, now: Date = Date(), calendar: Calendar = .current) throws -> SummaryAttempt {
        try store.transaction { state in
            var ledger = state.summaryLedger ?? SummaryLedgerState()
            // A persisted identity is never dispatched twice, even after a restart.
            guard !ledger.attempts.contains(where: { $0.id == id }), SummaryRate.supported.contains(rate),
                  (1...100_000).contains(inputBound), (1...1024).contains(outputBound) else { throw SummaryError.ledger }
            let reservation = Int64(inputBound) * max(rate.input, rate.cacheWrite) + Int64(outputBound) * rate.output
            let usage = Self.usage(ledger, now: now, calendar: calendar)
            guard ledger.settings.enabled, reservation <= usage.remaining else { throw SummaryError.budget }
            let attempt = SummaryAttempt(id: id, startedAt: now, month: Self.month(now, calendar: calendar), rate: rate, reservation: reservation)
            ledger.attempts.append(attempt); state.summaryLedger = ledger
            return attempt
        }
    }
    public func finish(id: String, outcome: SummaryOutcome, tokens: SummaryTokens?, responseID: String?, priced: Bool, failure: SummaryFailure? = nil) throws {
        try store.transaction { state in
            guard var ledger = state.summaryLedger, let index = ledger.attempts.firstIndex(where: { $0.id == id }) else { throw SummaryError.ledger }
            var attempt = ledger.attempts[index]
            if attempt.outcome != .reserved { return } // Exactly-once settlement.
            if let responseID, ledger.attempts.contains(where: { $0.id != id && $0.responseID == responseID }) { throw SummaryError.ledger }
            attempt.tokens = tokens?.valid == true ? tokens : nil
            attempt.responseID = responseID.map { String($0.prefix(256)) }
            attempt.cost = priced ? attempt.tokens.flatMap { attempt.rate.price($0) } : nil
            attempt.outcome = outcome
            attempt.failure = failure
            if let failure { ledger.failure = failure }
            ledger.attempts[index] = attempt; state.summaryLedger = ledger
        }
    }
    public func clearFailure() throws {
        try store.transaction { state in
            var ledger = state.summaryLedger ?? SummaryLedgerState()
            ledger.failure = nil; state.summaryLedger = ledger
        }
    }
    public func markSuccessful(id: String) throws {
        guard try state().attempts.contains(where: { $0.id == id && $0.outcome != .success }) else { return }
        try store.transaction { state in
            guard var ledger = state.summaryLedger, let index = ledger.attempts.firstIndex(where: { $0.id == id }) else { return }
            ledger.attempts[index].outcome = .success
            state.summaryLedger = ledger
        }
    }

}
