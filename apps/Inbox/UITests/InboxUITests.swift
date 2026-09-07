import XCTest

@MainActor
final class InboxUITests: XCTestCase {
    private func launchDemo() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.buttons["capture"].waitForExistence(timeout: 10))
        return app
    }

    private func attachScreen(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func queuedActions(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "queued action")).firstMatch
    }

    private func launchReviewDemo(links: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--review-demo", "--reset-review-demo"]
        if links { app.launchArguments.append("--review-demo-links") }
        app.launch()
        XCTAssertTrue(app.buttons["reviewStart"].waitForExistence(timeout: 10))
        app.buttons["reviewStart"].tap()
        XCTAssertTrue(app.staticTexts["reviewItemTitle"].waitForExistence(timeout: 5))
        return app
    }

    func testReviewCapsAtTenAndSkipKeepsSavedItems() {
        let app = launchReviewDemo()
        XCTAssertEqual(app.staticTexts["reviewProgress"].label, "0 of 10 reviewed · 0 saved · 0 skipped")
        attachScreen("Review starts with ten oldest synthetic items", app: app)
        for index in 1...10 {
            XCTAssertEqual(app.staticTexts["reviewItemTitle"].label, "Review sample \(String(format: "%02d", index))")
            app.buttons["reviewSkip"].tap()
        }
        XCTAssertTrue(app.staticTexts["Review complete"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["reviewProgress"].label, "10 of 10 reviewed · 0 saved · 10 skipped")
        XCTAssertFalse(app.staticTexts["reviewItemTitle"].exists)
        attachScreen("Review complete without automatic refill", app: app)
        app.buttons["Close review"].tap()
        XCTAssertFalse(queuedActions(in: app).exists)
        app.buttons["reviewStart"].tap()
        XCTAssertTrue(app.staticTexts["Review complete"].waitForExistence(timeout: 5))
        app.buttons["Start a new review"].tap()
        XCTAssertEqual(app.staticTexts["reviewItemTitle"].label, "Review sample 01")
        XCTAssertEqual(app.staticTexts["reviewProgress"].label, "0 of 10 reviewed · 0 saved · 0 skipped")
    }

    func testReviewClassificationWaitsForMacAndPersistsQueue() {
        let app = launchReviewDemo()
        app.buttons["reviewExplore"].tap()
        XCTAssertTrue(app.staticTexts["Waiting for Mac confirmation"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["reviewItemTitle"].label, "Review sample 01")
        XCTAssertEqual(app.staticTexts["reviewProgress"].label, "0 of 10 reviewed · 0 saved · 0 skipped")
        XCTAssertFalse(app.buttons["reviewExplore"].isEnabled)
        XCTAssertFalse(app.buttons["reviewSkip"].isEnabled)
        XCTAssertFalse(app.buttons["reviewUndo"].exists)
        attachScreen("Classification awaits Mac confirmation", app: app)
        app.buttons["Close review"].tap()
        XCTAssertTrue(queuedActions(in: app).waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["--review-demo"]
        app.launch()
        XCTAssertTrue(queuedActions(in: app).waitForExistence(timeout: 10))
        app.buttons["reviewStart"].tap()
        XCTAssertTrue(app.staticTexts["reviewItemTitle"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["reviewItemTitle"].label, "Review sample 01")
        XCTAssertEqual(app.staticTexts["reviewProgress"].label, "0 of 10 reviewed · 0 saved · 0 skipped")
        XCTAssertFalse(app.buttons["reviewExplore"].isEnabled)
        XCTAssertFalse(app.buttons["reviewSkip"].isEnabled)
        attachScreen("Persisted classification stays queued after restart", app: app)
    }

    func testReviewShowsSavedLinkCards() {
        let app = launchReviewDemo(links: true)
        app.swipeUp()
        for domain in ["example.com", "example.org"] {
            XCTAssertTrue(app.staticTexts[domain].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts[domain].isHittable)
        }
        for url in ["https://example.com/review-one", "https://example.org/review-two"] {
            let link = app.buttons[url]
            XCTAssertTrue(link.exists)
            XCTAssertTrue(link.isHittable)
        }
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "Review sample 01")).count, 2)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "Synthetic review item. Choose a workflow or skip for later.")).count, 2)
        attachScreen("Saved link cards show title domain excerpt and all URLs", app: app)
    }

    func testCapturePersistsAcrossTermination() {
        let app = launchDemo()
        let title = "Simulator capture \(UUID().uuidString.prefix(8))"
        app.buttons["capture"].tap()
        let titleField = app.descendants(matching: .any).matching(identifier: "draftTitle").firstMatch
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["saveDraft"].isEnabled)
        titleField.tap()
        titleField.typeText(title)
        app.buttons["saveDraft"].tap()
        XCTAssertTrue(queuedActions(in: app).waitForExistence(timeout: 5))
        queuedActions(in: app).tap()
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Waiting for confirmation"].firstMatch.exists)
        attachScreen("Queued capture before restart", app: app)

        app.terminate()
        app.launch()
        XCTAssertTrue(queuedActions(in: app).waitForExistence(timeout: 10))
        queuedActions(in: app).tap()
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Waiting for confirmation"].firstMatch.exists)
        attachScreen("Queued capture after restart", app: app)
    }

    func testBrowseDetailEditAndSearch() {
        let app = launchDemo()
        let seedTitle = "Plan a quiet weekend"
        XCTAssertTrue(app.staticTexts[seedTitle].waitForExistence(timeout: 5))
        attachScreen("Inbox with synthetic item", app: app)
        app.staticTexts[seedTitle].tap()
        XCTAssertTrue(app.staticTexts["Synthetic demo item. Choose a walk and bring a book."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Edit"].exists)
        attachScreen("Synthetic item details", app: app)
        app.buttons["Edit"].tap()
        let titleField = app.descendants(matching: .any).matching(identifier: "draftTitle").firstMatch
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        XCTAssertEqual(titleField.value as? String, seedTitle)
        app.buttons["Cancel"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.swipeDown()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("quiet")
        XCTAssertTrue(app.staticTexts[seedTitle].waitForExistence(timeout: 5))
        attachScreen("Search finds synthetic item", app: app)
        search.typeText(" nonexistent")
        XCTAssertTrue(app.staticTexts["No matching items"].waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(app.staticTexts["No matching items"].frame.maxY, search.frame.minY,
                                 "The search empty-state title must remain visible above the search field and keyboard.")
        attachScreen("Search empty state", app: app)
    }
}
