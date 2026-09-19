/// Rejects responses started before the currently observed account session.
/// The owning model serializes access to this identity and freshness token.
public struct AccountSession: Sendable {
    public private(set) var generation: UInt64 = 0
    public private(set) var accountID: String?

    public init() {}

    /// Capture `generation` before starting a request and pass that token back
    /// with its response. Even returning to the same account starts a new session.
    @discardableResult
    public mutating func accept(accountID: String?, generation: UInt64) -> Bool {
        guard generation == self.generation else { return false }
        if accountID != self.accountID {
            self.accountID = accountID
            self.generation &+= 1
        }
        return true
    }
}
