import Testing
@testable import ReadingCore

struct AccountSessionTests {
    @Test func newerAccountResponseRejectsAnOverlappingOldAccountResponse() {
        var session = AccountSession()
        let initial = session.accept(accountID: "A", generation: session.generation)
        #expect(initial)
        let overlappingRequests = session.generation
        let newAccount = session.accept(accountID: "B", generation: overlappingRequests)
        let staleAccount = session.accept(accountID: "A", generation: overlappingRequests)
        #expect(newAccount && !staleAccount)
        #expect(session.accountID == "B")
    }

    @Test func returningToTheOriginalAccountDoesNotReviveItsOldRequests() {
        var session = AccountSession()
        session.accept(accountID: "A", generation: session.generation)
        let originalA = session.generation
        session.accept(accountID: "B", generation: session.generation)
        let returnedToA = session.accept(accountID: "A", generation: session.generation)
        let currentA = session.generation
        let acceptedStale = session.accept(accountID: "A", generation: originalA)
        #expect(returnedToA && !acceptedStale)
        #expect(session.accountID == "A" && session.generation == currentA)
    }

    @Test func currentSameAccountResponsesKeepTheirSessionToken() {
        var session = AccountSession()
        session.accept(accountID: "A", generation: session.generation)
        let token = session.generation
        let first = session.accept(accountID: "A", generation: token)
        let second = session.accept(accountID: "A", generation: token)
        #expect(first && second)
        #expect(session.generation == token && session.accountID == "A")
    }

    @Test func signingOutInvalidatesPendingAccountResponses() {
        var session = AccountSession()
        session.accept(accountID: "A", generation: session.generation)
        let oldAccount = session.generation
        let signedOut = session.accept(accountID: nil, generation: oldAccount)
        let staleAccount = session.accept(accountID: "A", generation: oldAccount)
        #expect(signedOut && !staleAccount)
        #expect(session.accountID == nil)
    }
}
