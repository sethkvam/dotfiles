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
#if os(macOS)
    func testReaderActionsStayAboveCollectionStatus() {
        let app = launch()
        let window = surface(app)
        let action = window.buttons["mark-read-button"]
        XCTAssertTrue(action.waitForExistence(timeout: 10))
        let status = window.staticTexts["collection-status"]
        XCTAssertTrue(window.frame.contains(action.frame))
        XCTAssertLessThanOrEqual(action.frame.maxY, status.frame.minY)
        XCTAssertTrue(action.isHittable)
        capture(app, "reader-visible-actions")
    }
#endif
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--demo", "--root", "/tmp/lrqa-\(UUID().uuidString)"] + extra
#if os(macOS)
        // XCTest's long TMPDIR can exceed sockaddr_un's path limit.
        // All platforms use an explicit short, isolated root above.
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
    private func surface(_ app: XCUIApplication) -> XCUIElement {
#if os(macOS)
        // Choose the library window by its persistent status, not an arbitrary
        // restored, closed, or auxiliary window.
        return app.windows.containing(.staticText, identifier: "collection-status").firstMatch
#else
        return app
#endif
    }
    private func firstRow(_ app: XCUIApplication) -> XCUIElement {
        surface(app).buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-row-'")).firstMatch
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: surface(app).screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if name.hasPrefix("reader-") {
#if os(macOS)
            let platform = "mac"
#else
            let platform = "iphone"
#endif
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/\(name)-\(platform).png"))
        }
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
#if os(iOS)
    func testCategoryCreateAssignFilterHistoryAndDelete() {
        let app = launch()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        app.buttons["Library actions"].tap()
        app.buttons["manage-categories-button"].tap()
        app.buttons["category-create-button"].tap()
        let field = app.textFields["category-name-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText("Weekend")
        app.buttons["category-save-button"].tap()
        XCTAssertTrue(app.buttons["category-create-button"].waitForExistence(timeout: 5))
        capture(app, "reader-categories-manager")
        app.buttons["Done"].tap()
        let original = firstRow(app).identifier
        firstRow(app).tap()
        app.buttons["category-assignment-menu"].tap()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'category-toggle-'")).firstMatch.tap()
        capture(app, "reader-category-assigned")
        app.buttons["Close reader"].tap()
        app.buttons["category-filter-picker"].tap()
        app.buttons["Weekend"].tap()
        XCTAssertTrue(app.buttons[original].waitForExistence(timeout: 5))
        app.buttons[original].tap()
        app.buttons["mark-read-button"].tap()
        showHistory(app)
        XCTAssertTrue(app.buttons[original].waitForExistence(timeout: 5))
        capture(app, "reader-category-history")
        app.buttons["Library actions"].tap()
        app.buttons["manage-categories-button"].tap()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'category-delete-'")).firstMatch.tap()
        app.alerts.buttons["Delete"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons[original].waitForExistence(timeout: 5), "Deleting a category keeps the link")
    }
#endif
    func testUnreadOpenAndExplicitRead() {
        let app = launch()
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        capture(app, "Library")
        row.tap()
        XCTAssertTrue(app.buttons["open-original-button"].waitForExistence(timeout: 5))
        capture(app, "Link detail")
        app.buttons["open-original-button"].tap()
        app.activate()
        XCTAssertTrue(app.buttons["mark-read-button"].waitForExistence(timeout: 5), "Open must leave the selected link unread")
        app.buttons["mark-read-button"].tap()
        XCTAssertTrue(app.buttons["undo-button"].waitForExistence(timeout: 5))
        capture(app, "Marked read with Undo")
    }

    func testReaderContentAppearsAndCanRefresh() {
        let app = launch()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        firstRow(app).tap()
        XCTAssertTrue(surface(app).buttons["open-original-button"].waitForExistence(timeout: 5))
        let article = surface(app).webViews.firstMatch
        XCTAssertTrue(article.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(article.staticTexts.matching(NSPredicate(format: "label CONTAINS 'This synthetic article is saved'")).firstMatch.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(surface(app).buttons["mark-read-button"].exists, "Viewing an article must leave its decision unread")
        capture(app, "reader-ready")
        app.swipeUp()
        capture(app, "reader-scrolled")
        app.swipeDown()
        let refresh = surface(app).buttons["content-refresh-button"]
        XCTAssertTrue(refresh.waitForExistence(timeout: 5))
        refresh.tap()
        XCTAssertTrue(article.waitForExistence(timeout: 8))
        XCTAssertTrue(surface(app).buttons["mark-read-button"].exists)
        capture(app, "reader-refreshed")
    }
    func testReaderUnavailableKeepsDecisionsAvailable() {
        let app = launch(["--reader-unavailable"])
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        firstRow(app).tap()
        XCTAssertTrue(surface(app).buttons["content-retry-button"].waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(surface(app).buttons["open-original-button"].exists)
        XCTAssertTrue(surface(app).buttons["mark-read-button"].isEnabled)
        capture(app, "reader-unavailable")
    }
    func testReaderFailedRefreshRetainsBody() {
        let app = launch(["--reader-refresh-failure"])
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        firstRow(app).tap()
        XCTAssertTrue(surface(app).webViews.firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        surface(app).buttons["content-refresh-button"].tap()
        let stale = surface(app).staticTexts.matching(NSPredicate(format: "label CONTAINS 'Saved copy · refresh available' OR value CONTAINS 'Saved copy · refresh available'")).firstMatch
        XCTAssertTrue(stale.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(surface(app).webViews.firstMatch.exists)
        XCTAssertTrue(surface(app).buttons["mark-read-button"].exists)
        XCTAssertTrue(surface(app).webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'This synthetic article is saved'")).firstMatch.waitForExistence(timeout: 10))
        capture(app, "reader-refresh-failure")
    }
    func testReaderCachedArticleSurvivesRelaunch() {
        let app = launch()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        let originalID = firstRow(app).identifier
        firstRow(app).tap()
        XCTAssertTrue(surface(app).webViews.firstMatch.waitForExistence(timeout: 12))
        XCTAssertTrue(surface(app).webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'This synthetic article is saved'")).firstMatch.waitForExistence(timeout: 10))
        app.terminate()
        // On iPhone this makes a fresh service refuse a download; the saved body must still render.
        app.launchArguments += ["--reader-unavailable"]
        app.launch()
#if os(macOS)
        app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
#endif
        XCTAssertTrue(surface(app).buttons[originalID].waitForExistence(timeout: 8))
        surface(app).buttons[originalID].tap()
        XCTAssertTrue(surface(app).webViews.firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(surface(app).buttons["mark-read-button"].exists)
        XCTAssertFalse(surface(app).buttons["content-retry-button"].exists)
        XCTAssertTrue(surface(app).webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'This synthetic article is saved'")).firstMatch.waitForExistence(timeout: 10))
        capture(app, "reader-cached-relaunch")
    }
    func testUndoAndDismiss() {
        let app = launch()
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        let originalID = row.identifier
        row.tap()
        XCTAssertTrue(surface(app).buttons["dismiss-button"].waitForExistence(timeout: 5))
        surface(app).buttons["dismiss-button"].tap()
        XCTAssertTrue(surface(app).buttons["undo-button"].waitForExistence(timeout: 5))
        XCTAssertFalse(surface(app).buttons[originalID].exists)
        surface(app).buttons["undo-button"].tap()
        XCTAssertTrue(surface(app).buttons[originalID].waitForExistence(timeout: 5))
        capture(app, "Undo restored unread")
    }
    func testHistoryRestore() {
        let app = launch()
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        let originalID = row.identifier
        row.tap()
        XCTAssertTrue(surface(app).buttons["mark-read-button"].waitForExistence(timeout: 5))
        surface(app).buttons["mark-read-button"].tap()
        XCTAssertTrue(surface(app).buttons["undo-button"].waitForExistence(timeout: 5))
        showHistory(app)
        XCTAssertTrue(surface(app).buttons[originalID].waitForExistence(timeout: 8))
        capture(app, "Searchable history")
        surface(app).buttons[originalID].tap()
        XCTAssertTrue(surface(app).buttons["restore-button"].waitForExistence(timeout: 5))
        surface(app).buttons["restore-button"].tap()
        XCTAssertTrue(surface(app).buttons[originalID].waitForNonExistence(timeout: 5))
    }
    func testSearchEmptyState() {
        let app = launch()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap(); search.typeText("no such link")
        XCTAssertTrue(surface(app).staticTexts.matching(NSPredicate(format: "label == 'No matching links'")).firstMatch.waitForExistence(timeout: 5))
        capture(app, "Empty search")
    }
    func testFailureStateIsVisible() {
        let app = launch(["--failure-demo"])
#if os(macOS)
        XCTAssertTrue(surface(app).staticTexts.matching(NSPredicate(format: "value CONTAINS[c] 'failed'")).firstMatch.waitForExistence(timeout: 8))
#else
        XCTAssertTrue(surface(app).staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'failed'")).firstMatch.waitForExistence(timeout: 8))
#endif
        XCTAssertTrue(firstRow(app).exists, "Collection failure must keep saved links visible")
        capture(app, "Collection failure keeps links")
    }
    func testEmptyLibrary() {
        let app = launch(["--empty-demo"])
        XCTAssertTrue(surface(app).staticTexts.matching(NSPredicate(format: "label == 'All caught up'")).firstMatch.waitForExistence(timeout: 8))
        capture(app, "Empty library")
    }
#if os(iOS)
    func testLargeTextDetailAndSheetDismissal() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--demo", "--root", "/tmp/lrqa-\(UUID().uuidString)", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        capture(app, "Large text library")
        firstRow(app).tap()
        XCTAssertTrue(surface(app).buttons["open-original-button"].waitForExistence(timeout: 5))
        // The native sheet is scrollable at accessibility text sizes.
        app.swipeUp()
        capture(app, "Large text detail")
        let close = surface(app).buttons["Close reader"]
        if !close.isHittable { app.swipeDown() }
        close.tap()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 5))
    }
#endif
}
