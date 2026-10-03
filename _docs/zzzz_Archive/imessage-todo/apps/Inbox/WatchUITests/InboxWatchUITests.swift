import XCTest

@MainActor
final class InboxWatchUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }
    private func attachScreen(_ name: String, app: XCUIApplication) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = "\(name) hierarchy"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<20 where !element.exists || !element.isHittable {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
            start.press(forDuration: 0.1, thenDragTo: end)
        }
    }

    func testCaptureOpensSystemTextInput() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.buttons["capture"].waitForExistence(timeout: 15))
        app.buttons["capture"].tap()
        let title = app.descendants(matching: .any).matching(identifier: "draftTitle").firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["saveDraft"].isEnabled)
        attachScreen("Watch capture form", app: app)
        title.tap()
        let systemInput = app.textViews.firstMatch
        XCTAssertTrue(systemInput.waitForExistence(timeout: 10))
        let draft = "Watch draft \(UUID().uuidString.prefix(4))"
        systemInput.typeText(draft)
        XCTAssertEqual(systemInput.value as? String, draft)
        attachScreen("Watch system text input", app: app)
        app.buttons["Done"].tap()
        XCTAssertEqual(title.value as? String, draft)
        XCTAssertTrue(app.buttons["saveDraft"].isEnabled)
        attachScreen("Watch draft ready to save", app: app)
        app.buttons["saveDraft"].tap()
        let queued = queuedActions(in: app)
        XCTAssertTrue(queued.waitForExistence(timeout: 5))
        queued.tap()
        let queuedDraft = app.staticTexts[draft].firstMatch
        reveal(queuedDraft, in: app)
        XCTAssertTrue(queuedDraft.exists)
        attachScreen("Watch capture queued", app: app)
    }

    /// Run after the completion test or after an external simulator restart.
    /// Leaves the existing queue intact so receipts can be inspected later.
    func testExistingCompletionIsWaitingForConfirmation() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        inspectQueuedCompletion(in: app)
    }

    func testPendingItemExplainsConfirmation() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        let seed = app.buttons["Plan a quiet weekend"].firstMatch
        XCTAssertTrue(seed.waitForExistence(timeout: 15))
        reveal(seed, in: app)
        seed.tap()
        let waiting = app.staticTexts["Waiting for Mac confirmation"].firstMatch
        reveal(waiting, in: app)
        XCTAssertTrue(waiting.exists)
        XCTAssertFalse(app.buttons["Mark done"].isEnabled)
        app.swipeUp()
        attachScreen("Watch item explains pending completion", app: app)
    }

    private func inspectQueuedCompletion(in app: XCUIApplication) {
        let queued = queuedActions(in: app)
        XCTAssertTrue(queued.waitForExistence(timeout: 15))
        attachScreen("Watch retained queue on launch", app: app)
        reveal(queued, in: app)
        queued.tap()
        // A native list can restore its scroll position; start at the top.
        app.swipeDown()
        app.swipeDown()
        let status = app.staticTexts["Set status to done"].firstMatch
        reveal(status, in: app)
        XCTAssertTrue(status.exists)
        let waiting = app.staticTexts["Waiting for confirmation"].firstMatch
        XCTAssertTrue(waiting.exists)
        attachScreen("Watch completion retained after restart", app: app)
    }

    private func queuedActions(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", " queued")).firstMatch
    }

    func testCompletionQueuesPendingAction() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.buttons["capture"].waitForExistence(timeout: 15))
        attachScreen("Watch recent items", app: app)

        let seed = app.buttons["Plan a quiet weekend"].firstMatch
        XCTAssertTrue(seed.waitForExistence(timeout: 5))
        reveal(seed, in: app)
        seed.tap()
        let complete = app.buttons["Mark done"]
        XCTAssertTrue(complete.waitForExistence(timeout: 5))
        reveal(complete, in: app)
        attachScreen("Watch item before completion", app: app)
        // Demo queues survive runs; never clear an uncertain action for a test.
        if complete.isEnabled { complete.tap() }
        XCTAssertFalse(complete.isEnabled)
        let waiting = app.staticTexts["Waiting for Mac confirmation"].firstMatch
        reveal(waiting, in: app)
        XCTAssertTrue(waiting.exists)
        app.swipeUp()
        attachScreen("Watch queued completion", app: app)
    }
}
