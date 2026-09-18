import XCTest

final class LibraryUITests: XCTestCase {
#if os(macOS)
    func testCollectionStatusSurvivesHiddenSidebar() {
        let app = launch(["--empty-demo", "--failure-demo"])
        let window = app.windows.firstMatch
        let show = window.buttons["Show Sidebar"]
        if show.waitForExistence(timeout: 2) { show.click() }
        let toggle = window.buttons["Hide Sidebar"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 8), app.debugDescription)
        toggle.click()
        let status = window.staticTexts["collection-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(status.frame.height, 0)
        XCTAssertTrue(window.frame.contains(status.frame), "The status must stay inside the visible window")
        capture(app, "Collection status with hidden sidebar")
    }
    func testCollectionCommandsShowAnOutcome() {
        let app = launch(["--empty-demo"])
        let window = app.windows.firstMatch
        let menu = window.menuButtons["ellipsis.circle"]
        XCTAssertTrue(menu.waitForExistence(timeout: 8), app.debugDescription)
        menu.click()
        app.menuItems["Collect now"].click()
        let status = window.staticTexts["collection-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue(status.value as? String == "Synthetic library · collection is off")
        menu.click()
        app.menuItems["Import previous month"].click()
        let confirmation = app.sheets.firstMatch
        XCTAssertTrue(confirmation.buttons["Import"].waitForExistence(timeout: 3))
        confirmation.buttons["Import"].click()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        // Static text can be non-hittable while visibly rendered on macOS.
        // Check its window bounds; rendered evidence is inspected separately.
        XCTAssertGreaterThan(status.frame.height, 0)
        XCTAssertTrue(window.frame.contains(status.frame))
        capture(app, "Collection result stays visible")
    }
    func testLargeConversationPickerStaysBoundedAndSelectable() {
        let app = launch()
        let menu = app.menuButtons["ellipsis.circle"]
        XCTAssertTrue(menu.waitForExistence(timeout: 8), app.debugDescription)
        menu.click()
        app.menuItems["Set up collection"].click()
        app.buttons["load-conversations"].click()
        let last = app.buttons["conversation-synthetic-self"]
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "value == '301 conversations'")).firstMatch.waitForExistence(timeout: 8))
        let sheet = app.sheets.firstMatch
        XCTAssertLessThanOrEqual(sheet.frame.height, 640, "Conversation count must not grow the sheet beyond the screen")
        XCTAssertTrue(app.buttons["Close"].isHittable)
        let search = app.textFields["conversation-search"]
        XCTAssertTrue(search.isHittable)
        search.click(); search.typeText("no matching conversation")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "value CONTAINS 'No matching conversations'")).firstMatch.waitForExistence(timeout: 3))
        search.typeKey("a", modifierFlags: .command); search.typeText("self")
        XCTAssertTrue(last.isHittable, "Search must expose a conversation beyond the initial viewport")
        capture(app, "Searchable conversation picker")
        last.click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }
#endif
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--demo"] + extra
#if os(macOS)
        // XCTest's long TMPDIR can exceed sockaddr_un's path limit.
        app.launchArguments += ["--root", "/tmp/Later-UI-\(UUID().uuidString)"]
#endif
        app.launch()
#if os(macOS)
        app.activate()
        // macOS can restore the previous test's closed-window state.
        if !app.windows.firstMatch.waitForExistence(timeout: 8) {
            app.typeKey("n", modifierFlags: .command)
        }
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5))
#endif
        return app
    }
    private func firstRow(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-row-'")).firstMatch
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    private func showHistory(_ app: XCUIApplication) {
#if os(macOS)
        let history = app.descendants(matching: .any).matching(identifier: "nav-history").firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        history.click()
#else
        app.buttons["tab-picker"].tap()
        app.buttons["History"].tap()
#endif
    }
    func testUnreadOpenAndExplicitRead() {
        let app = launch()
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        capture(app, "Library")
        row.tap()
        XCTAssertTrue(app.buttons["open-button"].waitForExistence(timeout: 5))
        capture(app, "Link detail")
        app.buttons["open-button"].tap()
        app.activate()
        XCTAssertTrue(app.buttons["mark-read-button"].waitForExistence(timeout: 5), "Open must leave the selected link unread")
        app.buttons["mark-read-button"].tap()
        XCTAssertTrue(app.buttons["undo-button"].waitForExistence(timeout: 5))
        capture(app, "Marked read with Undo")
    }
    func testUndoAndDismiss() {
        let app = launch()
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        let originalID = row.identifier
        row.tap()
        XCTAssertTrue(app.buttons["dismiss-button"].waitForExistence(timeout: 5))
        app.buttons["dismiss-button"].tap()
        XCTAssertTrue(app.buttons["undo-button"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons[originalID].exists)
        app.buttons["undo-button"].tap()
        XCTAssertTrue(app.buttons[originalID].waitForExistence(timeout: 5))
        capture(app, "Undo restored unread")
    }
    func testHistoryRestore() {
        let app = launch()
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        let originalID = row.identifier
        row.tap()
        XCTAssertTrue(app.buttons["mark-read-button"].waitForExistence(timeout: 5))
        app.buttons["mark-read-button"].tap()
        XCTAssertTrue(app.buttons["undo-button"].waitForExistence(timeout: 5))
        showHistory(app)
        XCTAssertTrue(app.buttons[originalID].waitForExistence(timeout: 8))
        capture(app, "Searchable history")
        app.buttons[originalID].tap()
        XCTAssertTrue(app.buttons["restore-button"].waitForExistence(timeout: 5))
        app.buttons["restore-button"].tap()
        XCTAssertTrue(app.buttons[originalID].waitForNonExistence(timeout: 5))
    }
    func testSearchEmptyState() {
        let app = launch()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap(); search.typeText("no such link")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == 'No matching links'")).firstMatch.waitForExistence(timeout: 5))
        capture(app, "Empty search")
    }
    func testFailureStateIsVisible() {
        let app = launch(["--failure-demo"])
#if os(macOS)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "value CONTAINS[c] 'failed'")).firstMatch.waitForExistence(timeout: 8))
#else
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'failed'")).firstMatch.waitForExistence(timeout: 8))
#endif
        XCTAssertTrue(firstRow(app).exists, "Collection failure must keep saved links visible")
        capture(app, "Collection failure keeps links")
    }
    func testEmptyLibrary() {
        let app = launch(["--empty-demo"])
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == 'All caught up'")).firstMatch.waitForExistence(timeout: 8))
        capture(app, "Empty library")
    }
#if os(iOS)
    func testLargeTextDetailAndSheetDismissal() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--demo", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        capture(app, "Large text library")
        firstRow(app).tap()
        XCTAssertTrue(app.buttons["open-button"].waitForExistence(timeout: 5))
        // The native sheet is scrollable at accessibility text sizes.
        app.swipeUp()
        capture(app, "Large text detail")
        let close = app.buttons["Close"]
        if !close.isHittable { app.swipeDown() }
        close.tap()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 5))
    }
#endif
}
