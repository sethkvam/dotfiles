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
