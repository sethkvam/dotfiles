import XCTest

final class LibraryUITests: XCTestCase {
#if os(macOS)
    func testFocusListReturnsKeyboardNavigationToSelectedRow() {
        let app = launch()
        let rows = surface(app).buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-row-'"))
        let first = rows.element(boundBy: 0)
        let second = rows.element(boundBy: 1)
        XCTAssertTrue(second.waitForExistence(timeout: 8))
        first.click()
        app.buttons["reader-notes-button"].click()
        app.buttons["focus-list"].click()
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertEqual(second.value as? String, "Selected", "Focus list makes Down select the next row")
        app.typeKey(.return, modifierFlags: [])
        app.buttons["focus-list"].click()
        app.typeKey(.upArrow, modifierFlags: [])
        XCTAssertEqual(first.value as? String, "Selected", "Focus list works again after entering the reader")
        capture(app, "list-timestamp-and-single-focus-ring")
    }

    func testSummaryTitleEditingPreservesSourceAndUnreadDecision() {
        let app = launch()
        let window = surface(app)
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        openReader(app, row: row)
        XCTAssertTrue(window.buttons["mark-read-button"].isHittable)
        XCTAssertTrue(window.frame.contains(window.buttons["collection-status-button"].frame))
        app.buttons["edit-title-button"].click()
        let field = app.textFields["summary-title-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click(); field.typeKey("a", modifierFlags: .command)
        let title = "A deliberately quieter online reading habit with a long title that remains readable in a compact window"
        field.typeText(title)
        app.buttons["save-summary-title-button"].click()
        let updated = NSPredicate { _, _ in
            let heading = app.staticTexts["reader-title"].staticTexts.firstMatch
            return heading.label.contains(title) || (heading.value as? String ?? "").contains(title)
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: updated, object: nil)], timeout: 5), .completed)
        XCTAssertTrue(row.label.contains(title), "The list and reader share the owner title")
        XCTAssertTrue(app.buttons["mark-read-button"].isEnabled, "Editing leaves it unread")
        window.scrollViews.element(boundBy: 1).scroll(byDeltaX: 0, deltaY: -800)
        app.disclosureTriangles["Details"].coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 24, dy: 8)).click()
        XCTAssertTrue(app.staticTexts["reader-source-title"].waitForExistence(timeout: 5))
        capture(app, "reading-desk-title-details")
    }

    func testReadingDeskSelectionQuickFindAndCompletion() {
        let app = launch()
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        let original = row.identifier
        row.click()
        XCTAssertEqual(row.value as? String, "Selected")
        XCTAssertTrue(app.buttons["mark-read-button"].waitForExistence(timeout: 5))
        XCTAssertTrue(row.exists, "The list remains beside the reader")
        XCTAssertFalse(app.buttons["read-item"].exists)
        let second = surface(app).buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-row-'")).element(boundBy: 1)
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertEqual(second.value as? String, "Selected", "Down selects the adjacent visible item")
        app.typeKey(.return, modifierFlags: [])
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertEqual(second.value as? String, "Selected", "Reader keys do not move list selection")
        second.click()
        XCTAssertEqual(second.value as? String, "Selected")
        XCTAssertNotEqual(row.value as? String, "Selected")
        row.click()
        XCTAssertTrue(app.buttons["download-now-button"].waitForExistence(timeout: 5))
        app.typeKey("k", modifierFlags: .command)
        let search = app.textFields["quick-find-query"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        app.typeText("no such link")
        XCTAssertTrue(app.staticTexts["No matches"].waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "Selected")
        app.buttons["quick-find"].click()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.typeText("room for reading")
        let result = app.buttons["quick-find-result-https://example.com/reading"]
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        result.click()
        XCTAssertTrue(app.buttons["restore-button"].waitForExistence(timeout: 5))
        app.buttons["quick-find"].click()
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.typeText("batteries")
        let textResult = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'quick-find-result-' AND label CONTAINS 'Buy batteries'")).firstMatch
        XCTAssertTrue(textResult.waitForExistence(timeout: 5))
        textResult.click()
        XCTAssertTrue(app.staticTexts["text-content"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mark-read-at-end"].exists)
        XCTAssertFalse(app.buttons[original].exists)
        capture(app, "reading-desk-text")
    }

    func testCompactDeskRetainsReaderAndStatus() {
        let app = launch()
        let window = surface(app)
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -2, dy: -2))
        let compact = window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 718, dy: 498))
        corner.click(forDuration: 0.1, thenDragTo: compact)
        firstRow(app).click()
        XCTAssertTrue(app.staticTexts["reader-title"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mark-read-button"].isHittable)
        XCTAssertTrue(window.buttons["collection-status-button"].isHittable)
        capture(app, "reading-desk-compact")
        let compactCorner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))
            .withOffset(CGVector(dx: -2, dy: -2))
        let wide = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 1098, dy: 718))
        compactCorner.click(forDuration: 0.1, thenDragTo: wide)
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["reader-title"].isHittable)
        XCTAssertTrue(window.buttons["collection-status-button"].isHittable)
    }

    func testReadingDeskLightAppearance() {
        let app = launch(["--ui-light"])
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.click()
        XCTAssertTrue(app.staticTexts["reader-title"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["collection-status-button"].exists)
        capture(app, "reading-desk-light")
    }

    func testReaderPositionRestoresAfterBrowsingAnotherItem() {
        let app = launch()
        let rows = surface(app).buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-row-'"))
        let first = rows.element(boundBy: 0)
        let second = rows.element(boundBy: 1)
        XCTAssertTrue(second.waitForExistence(timeout: 8))
        first.click()
        app.buttons["download-now-button"].click()
        XCTAssertTrue(savedArticle(in: surface(app)).waitForExistence(timeout: 12))
        let title = app.staticTexts["reader-title"]
        let initialY = title.frame.minY
        let reader = app.scrollViews["reader-pane"]
        XCTAssertTrue(reader.waitForExistence(timeout: 5))
        reader.scroll(byDeltaX: 0, deltaY: -600)
        let scrolledY = title.frame.minY
        XCTAssertLessThan(scrolledY, initialY - 100)
        second.click()
        first.click()
        XCTAssertTrue(savedArticle(in: surface(app)).waitForExistence(timeout: 8))
        XCTAssertEqual(title.frame.minY, scrolledY, accuracy: 35)
        XCTAssertTrue(app.buttons["mark-read-button"].isEnabled)
        capture(app, "reading-desk-restored-position")
    }

    func testListDividerWidthRestoresAfterRelaunch() {
        let app = launch()
        let divider = surface(app).splitters.element(boundBy: 1)
        XCTAssertTrue(divider.waitForExistence(timeout: 8), app.debugDescription)
        let before = divider.frame.minX
        let sidebarDivider = surface(app).splitters.element(boundBy: 0).frame.minX
        let delta: CGFloat = before - sidebarDivider > 385 ? -65 : 65
        let start = divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.click(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: delta, dy: 0)))
        let preferred = divider.frame.minX
        XCTAssertGreaterThan(abs(preferred - before), 25, "The list/reader divider should resize")
        app.terminate()
        app.launch(); app.activate()
        if !surface(app).waitForExistence(timeout: 5) {
            app.typeKey("n", modifierFlags: .command)
        }
        let restored = surface(app).splitters.element(boundBy: 1)
        guard restored.waitForExistence(timeout: 8) else {
            XCTFail("The library window did not reopen: \(app.debugDescription)")
            return
        }
        XCTAssertEqual(restored.frame.minX, preferred, accuracy: 12, "The preferred width should survive relaunch")
        let reset = restored.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        reset.click(forDuration: 0.2, thenDragTo: reset.withOffset(CGVector(dx: -delta, dy: 0)))
    }

    func testCategoryCreateAssignFilterHistoryAndDelete() {
        let app = launch()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        let original = firstRow(app).identifier
        app.buttons["sidebar-manage-categories"].click()
        app.buttons["category-create-button"].click()
        app.textFields["category-name-field"].typeText("Weekend")
        app.buttons["category-save-button"].click()
        app.buttons["Done"].click()
        firstRow(app).click()
        app.menuButtons["category-assignment-menu"].click()
        app.menuItems.matching(NSPredicate(format: "identifier BEGINSWITH 'category-toggle-'")).firstMatch.click()
        XCTAssertEqual(firstRow(app).value as? String, "Selected", "Assignment keeps the reader selection")
        app.buttons["sidebar-category-Weekend"].click()
        let row = app.buttons[original]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(surface(app).buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-row-'")).count, 1)
        app.buttons["quick-find"].click()
        app.textFields["quick-find-query"].typeText("Weekend")
        XCTAssertTrue(app.buttons["quick-find-result-https://example.com/a-quieter-internet"].waitForExistence(timeout: 5))
        app.buttons["quick-find-filter"].click()
        openReader(app, row: row)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["clear-search-button"].exists, "The search remains available")
        XCTAssertTrue(app.buttons["sidebar-category-Weekend"].isSelected, "The category remains selected")
        app.buttons["mark-read-button"].click()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["undo-button"].waitForExistence(timeout: 5))
        app.buttons["undo-button"].click()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.click()
        app.buttons["mark-read-button"].click()
        showHistory(app)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        app.buttons["sidebar-manage-categories"].click()
        XCTAssertTrue(app.buttons["category-create-button"].waitForExistence(timeout: 5), app.debugDescription)
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'category-edit-'")).firstMatch.click()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'category-delete-'")).firstMatch.click()
        app.sheets.buttons["Delete"].click()
        app.buttons["Done"].click()
        // The category query no longer matches after its name is deleted.
        app.buttons["clear-search-button"].click()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Deleting the category retains History")
        capture(app, "reader-quiet-category-history")
    }

    func testCreateItemsAndEditLongformNotes() {
        let app = launch(["--empty-demo"])
        let add = app.menuButtons["create-new-item"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.click(); app.menuItems["New link"].click()
        let url = app.textFields["new-link-url"]
        XCTAssertTrue(url.waitForExistence(timeout: 5))
        url.click(); url.typeText("https://example.com/manual")
        let notes = app.textViews["new-item-notes"]
        notes.click(); notes.typeText("Synthetic first paragraph.\n\nSecond paragraph stays intact.")
        app.buttons["confirm-create-item"].click()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 5))
        XCTAssertEqual(firstRow(app).value as? String, "Selected", "Creation reveals the saved item")
        openReader(app, row: firstRow(app))
        XCTAssertTrue(savedArticle(in: surface(app)).waitForExistence(timeout: 12))
        app.buttons["reader-notes-button"].click()
        XCTAssertTrue(app.buttons["edit-notes"].waitForExistence(timeout: 5))
        app.buttons["edit-notes"].click()
        let editor = app.textViews["notes-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.click(); editor.typeKey(.end, modifierFlags: .command)
        editor.typeText("\n\nAn additional synthetic note.")
        app.buttons["save-notes"].click()
        XCTAssertTrue(app.staticTexts["notes-preview"].waitForExistence(timeout: 5))
        let savedNotes = app.staticTexts["notes-preview"].staticTexts.firstMatch
        let updatedNotes = NSPredicate { _, _ in
            savedNotes.label.contains("additional synthetic note") || (savedNotes.value as? String ?? "").contains("additional synthetic note")
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: updatedNotes, object: nil)], timeout: 5), .completed, "Notes label: \(savedNotes.label); value: \(String(describing: savedNotes.value))")
        capture(app, "reader-notes-immediately-after-save")
        XCTAssertTrue(savedNotes.label.contains("Second paragraph") || (savedNotes.value as? String ?? "").contains("Second paragraph"))
        XCTAssertTrue(app.buttons["mark-read-button"].exists)
        add.click(); app.menuItems["New text"].click()
        let text = app.textViews["new-text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.click(); text.typeText("Synthetic manual text\n\nOne item with two paragraphs.")
        notes.click(); notes.typeText("Notes for the synthetic text.")
        app.buttons["confirm-create-item"].click()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 5))
        XCTAssertEqual(firstRow(app).value as? String, "Selected")
        openReader(app, row: firstRow(app))
        XCTAssertTrue(app.staticTexts["text-content"].waitForExistence(timeout: 5))
        app.buttons["reader-notes-button"].click()
        XCTAssertTrue(app.buttons["edit-notes"].waitForExistence(timeout: 5))
        app.buttons["edit-notes"].click()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.click(); editor.typeText(" Unsaved draft")
        app.buttons["Cancel"].click()
        XCTAssertTrue(savedNotes.label == "Notes for the synthetic text." || savedNotes.value as? String == "Notes for the synthetic text.")
        capture(app, "reader-quiet-manual-text")
    }

    func testDragCategoryAssignmentUndoAndRelaunch() {
        let app = launch()
        app.buttons["sidebar-manage-categories"].click()
        let create = app.buttons["category-create-button"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.click()
        app.textFields["category-name-field"].typeText("Parent")
        app.buttons["category-save-button"].click()
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.click()
        app.textFields["category-name-field"].typeText("Child")
        app.popUpButtons["category-parent-picker"].click()
        app.menuItems["Parent"].click()
        app.buttons["category-save-button"].click()
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        app.buttons["Done"].click()
        let source = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-row-' AND label CONTAINS 'quieter'")).firstMatch
        let child = app.buttons["sidebar-category-Child"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertTrue(child.waitForExistence(timeout: 5))
        if source.value as? String != "Selected" { source.click() }
        XCTAssertTrue(app.buttons["mark-read-button"].exists)
        source.click(forDuration: 0.5, thenDragTo: child)
        let undo = app.buttons["undo-button"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(undo.label.contains("Category Assignment"))
        child.click()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        undo.click()
        XCTAssertTrue(source.waitForNonExistence(timeout: 5))
        app.buttons["sidebar-category-Uncategorized"].click()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.click(forDuration: 0.5, thenDragTo: child)
        XCTAssertTrue(source.waitForNonExistence(timeout: 5), "Successful assignment immediately updates Uncategorized")
        app.terminate()
        app.launch(); app.activate()
        if !surface(app).waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        XCTAssertTrue(child.waitForExistence(timeout: 8))
        child.click()
        XCTAssertTrue(source.waitForExistence(timeout: 5), "Assignment survives relaunch")
        if source.value as? String != "Selected" { source.click() }
        XCTAssertTrue(app.buttons["mark-read-button"].exists, "Assignment preserves unread status")
        source.click(forDuration: 0.5, thenDragTo: child)
        XCTAssertFalse(app.buttons["undo-button"].exists, "An already assigned destination creates no new undo")
        capture(app, "Nested category assignment after relaunch")
    }

    func testCompactCategoryDraftSurvivesParentMenu() {
        let app = launch()
        app.buttons["sidebar-manage-categories"].click()
        let create = app.buttons["category-create-button"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.click()
        let name = app.textFields["category-name-field"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        // Typing without clicking verifies initial focus when replacing manager content.
        app.typeText("Parent")
        XCTAssertEqual(name.value as? String, "Parent")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.click()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        app.typeText("Child")
        let parent = app.popUpButtons["category-parent-picker"]
        parent.click()
        app.menuItems["Parent"].click()
        XCTAssertEqual(name.value as? String, "Child", "Native menu dismissal must preserve the draft")
        XCTAssertEqual(parent.value as? String, "Parent")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "value == 'Parent › Child' OR label == 'Parent › Child'")).firstMatch.exists)
        create.click()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(create.waitForExistence(timeout: 5), "Cancel returns to the manager in the same sheet")
        capture(app, "Compact category manager after keyboard editing")
    }

    func testCollectionStatusSurvivesHiddenSidebar() {
        let app = launch(["--empty-demo", "--failure-demo"])
        let window = app.windows.firstMatch
        let show = window.buttons["Show Sidebar"]
        if show.waitForExistence(timeout: 2) { show.click() }
        let toggle = window.buttons["Hide Sidebar"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 8), app.debugDescription)
        toggle.click()
        let status = window.buttons["collection-status-button"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(status.frame.height, 0)
        XCTAssertTrue(window.frame.contains(status.frame), "The status must stay inside the visible window")
        capture(app, "Collection status with hidden sidebar")
    }
    func testCollectionCommandsShowAnOutcome() {
        let app = launch(["--empty-demo"])
        let window = app.windows.firstMatch
        let menu = window.menuButtons["library-actions"]
        XCTAssertTrue(menu.waitForExistence(timeout: 8), app.debugDescription)
        let status = window.buttons["collection-status-button"]
        status.click()
        window.buttons["collection-detail-collect"].click()
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["collection-status"].exists)
        app.buttons["collection-status-button"].click()
        menu.click()
        app.menuItems["Import previous month…"].click()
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
        let menu = app.menuButtons["library-actions"]
        XCTAssertTrue(menu.waitForExistence(timeout: 8), app.debugDescription)
        menu.click()
        app.menuItems["Collection setup…"].click()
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
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        openReader(app, row: firstRow(app))
        let action = window.buttons["mark-read-button"]
        XCTAssertTrue(action.waitForExistence(timeout: 10))
        let status = window.buttons["collection-status-button"]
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
        return app.windows.containing(.button, identifier: "collection-status-button").firstMatch
#else
        return app
#endif
    }
    private func firstRow(_ app: XCUIApplication) -> XCUIElement {
        surface(app).buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-row-'")).firstMatch
    }
    private func openReader(_ app: XCUIApplication, row: XCUIElement) {
#if os(macOS)
        row.click()
        XCTAssertTrue(surface(app).buttons["mark-read-button"].waitForExistence(timeout: 5))
#else
        row.tap()
#endif
    }

    private func savedArticle(in surface: XCUIElement) -> XCUIElement {
        surface.webViews.staticTexts.matching(NSPredicate(
            format: "label CONTAINS 'This synthetic article is saved' OR value CONTAINS 'This synthetic article is saved'"
        )).firstMatch
    }
    private func activate(_ element: XCUIElement) {
#if os(macOS)
        element.click()
#else
        element.tap()
#endif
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
        app.buttons["nav-phone-history"].tap()
#endif
    }
#if os(iOS)
    /// Explicit live-provider check; ordinary UI runs stay synthetic and offline.
    func testPublicXDownloadedCopyAndLiveEmbed() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LATER_PUBLIC_READER_UI"] == "1",
                          "Requires explicit opt-in to the repository's public X example")
        let app = launch(["--public-reader-demo"])
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        let originalID = row.identifier
        row.tap()
        let download = app.buttons["download-now-button"]
        XCTAssertTrue(download.waitForExistence(timeout: 5))
        download.tap()
        let saved = app.staticTexts["x-downloaded-copy"]
        XCTAssertTrue(saved.waitForExistence(timeout: 20), app.debugDescription)
        let livePost = app.links["Visit this post on X"].firstMatch
        XCTAssertTrue(livePost.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertGreaterThanOrEqual(app.webViews.count, 2, "Saved content and the official live embed have separate web views")
        XCTAssertTrue(app.buttons["mark-read-button"].exists)
        capture(app, "reader-x-saved-and-live")
        let reload = app.buttons["Reload live post"].firstMatch
        for _ in 0..<4 {
            if reload.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(reload.isHittable)
        reload.tap()
        XCTAssertTrue(livePost.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(saved.exists)
        XCTAssertTrue(app.buttons["mark-read-button"].exists)
        app.swipeUp()
        capture(app, "reader-x-live-reloaded")
        app.buttons["Close reader"].tap()
        XCTAssertTrue(app.buttons[originalID].waitForExistence(timeout: 5), "Downloading and reloading keep the post unread")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-row-'")).count, 4)
    }

    func testSummaryTitleEditingPreservesSourceAndUnreadDecision() {
        let app = launch()
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        let originalID = row.identifier
        row.tap()
        let sourceTitle = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS 'A quieter corner of the internet'"
        )).firstMatch
        XCTAssertTrue(sourceTitle.waitForExistence(timeout: 5))
        app.buttons["edit-title-button"].tap()
        let field = app.textFields["summary-title-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let ownerTitle = "A deliberately quieter online reading habit"
        field.press(forDuration: 1.1)
        let selectAll = app.menuItems["Select All"]
        XCTAssertTrue(selectAll.waitForExistence(timeout: 3), app.debugDescription)
        selectAll.tap()
        field.typeText(ownerTitle)
        XCTAssertEqual(field.value as? String, ownerTitle)
        capture(app, "reader-summary-title-editor")
        app.buttons["save-summary-title-button"].tap()
        XCTAssertTrue(app.buttons["edit-title-button"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["reader-title"].label, ownerTitle, "The reader follows the list title immediately")
        XCTAssertTrue(app.buttons["mark-read-button"].exists)
        app.buttons["regenerate-title-button"].tap()
        let regenerate = app.buttons.matching(NSPredicate(
            format: "label == 'Regenerate title' AND identifier != 'regenerate-title-button'"
        )).firstMatch
        XCTAssertTrue(regenerate.waitForExistence(timeout: 5))
        capture(app, "reader-summary-regenerate-confirmation")
        regenerate.tap()
        XCTAssertTrue(app.buttons["edit-title-button"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["mark-read-button"].exists, "Title operations leave the reading decision unread")
        app.buttons["Close reader"].tap()
        let edited = app.buttons[originalID]
        XCTAssertTrue(edited.waitForExistence(timeout: 5))
        XCTAssertTrue(edited.label.contains(ownerTitle), "Pending regeneration keeps the usable owner title")
        XCTAssertFalse(edited.label.contains("A quieter corner of the internet"), "The owner title replaces the list title")
        capture(app, "reader-summary-edited-list")
        edited.tap()
        app.swipeUp()
        app.buttons["Details"].tap()
        XCTAssertTrue(sourceTitle.waitForExistence(timeout: 5), "Details preserves the publisher title")
        app.buttons["Close reader"].tap()
        showUnreadTexts(app)
        firstRow(app).tap()
        XCTAssertTrue(app.staticTexts["text-content"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["edit-title-button"].exists)
        XCTAssertFalse(app.buttons["regenerate-title-button"].exists)
        capture(app, "reader-summary-private-text")
    }

    func testCreateCategoryFromReaderAssignment() {
        let app = launch()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        firstRow(app).tap()
        app.swipeUp()
        app.buttons["Details"].tap()
        app.buttons["category-assignment-menu"].tap()
        app.buttons["assignment-new-category"].tap()
        let field = app.textFields["category-name-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); field.typeText("Reading")
        app.buttons["category-save-button"].tap()
        let menu = app.buttons["category-assignment-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'category-toggle-' AND label CONTAINS 'Reading'")).firstMatch.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertTrue((menu.value as? String)?.contains("Reading") == true)
    }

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
        app.swipeUp()
        app.buttons["Details"].tap()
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
        openReader(app, row: row)
        XCTAssertTrue(app.buttons["open-original-button"].waitForExistence(timeout: 5))
        capture(app, "Link detail")
        activate(app.buttons["open-original-button"])
        app.activate()
        XCTAssertTrue(app.buttons["mark-read-button"].waitForExistence(timeout: 5), "Open must leave the selected link unread")
        activate(app.buttons["mark-read-button"])
        XCTAssertTrue(app.buttons["undo-button"].waitForExistence(timeout: 5))
        capture(app, "Marked read with Undo")
    }

    private func showUnreadTexts(_ app: XCUIApplication) {
#if os(macOS)
        app.descendants(matching: .any).matching(identifier: "nav-unread-texts").firstMatch.click()
#else
        let option = app.buttons["nav-phone-unreadTexts"]
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        option.tap()
#endif
    }

    func testUnreadTextSectionsAndIndependentDecisions() {
        let app = launch()
        let library = surface(app)
        let links = library.staticTexts.matching(NSPredicate(format: "label == 'Unread Links' OR value == 'Unread Links'")).firstMatch
        XCTAssertTrue(links.waitForExistence(timeout: 8), app.debugDescription)
        capture(app, "reader-texts-unread-links")
        let batteries = library.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-row-' AND label BEGINSWITH 'Buy batteries'")).firstMatch
        let haircut = library.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-row-' AND label BEGINSWITH 'Book haircut'")).firstMatch
        XCTAssertFalse(batteries.exists, "Links and texts have separate lists")
        showUnreadTexts(app)
        XCTAssertTrue(batteries.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(haircut.exists)
        XCTAssertLessThan(batteries.frame.minY, haircut.frame.minY, "Source line order stays intact")
        let originalID = batteries.identifier
        let siblingID = haircut.identifier
        capture(app, "reader-texts-unread-texts")
        openReader(app, row: batteries)
        XCTAssertTrue(library.staticTexts["text-content"].waitForExistence(timeout: 5))
        XCTAssertTrue(library.buttons["mark-read-button"].exists, "Viewing a text keeps it unread")
        XCTAssertFalse(library.buttons["open-original-button"].exists)
        capture(app, "reader-texts-detail")
#if os(iOS)
        activate(library.buttons["Close text"])
        XCTAssertTrue(library.buttons[originalID].waitForExistence(timeout: 5), "Closing a text keeps it unread")
        activate(library.buttons[originalID])
#endif
        activate(library.buttons["mark-read-button"])
        XCTAssertTrue(library.buttons["undo-button"].waitForExistence(timeout: 5))
        XCTAssertFalse(library.buttons[originalID].exists)
        XCTAssertTrue(library.buttons[siblingID].exists, "The other source line remains unread")
        activate(library.buttons["undo-button"])
        XCTAssertTrue(library.buttons[originalID].waitForExistence(timeout: 5))
        activate(library.buttons[originalID])
        activate(dismissControl(in: app))
        XCTAssertTrue(library.buttons["undo-button"].waitForExistence(timeout: 5))
        XCTAssertTrue(library.buttons[siblingID].exists)
        showHistory(app)
        XCTAssertTrue(library.buttons[originalID].waitForExistence(timeout: 5))
        XCTAssertFalse(library.buttons[siblingID].exists)
        capture(app, "reader-texts-history")
        activate(library.buttons[originalID])
        XCTAssertTrue(library.buttons["restore-button"].waitForExistence(timeout: 5))
        activate(library.buttons["restore-button"])
        XCTAssertTrue(library.buttons[originalID].waitForNonExistence(timeout: 5))
        showUnreadTexts(app)
#if os(macOS)
        app.buttons["quick-find"].click()
        let search = app.textFields["quick-find-query"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.typeText("batteries")
        app.buttons["quick-find-filter"].click()
#else
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(library.buttons["undo-button"].exists, "Undo stays available while searching")
        XCTAssertTrue(search.isHittable)
        search.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 2) { search.tap() }
        search.typeText("batteries")
#endif
        XCTAssertTrue(library.buttons[originalID].waitForExistence(timeout: 5))
        XCTAssertFalse(library.buttons[siblingID].exists)
        capture(app, "reader-texts-search")
    }

#if os(iOS)
    func testCreateItemsAndEditLongformNotes() {
        let app = launch(["--empty-demo"])
        let create = app.buttons["create-new-item"]
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        create.tap()
        let link = app.textFields["new-link-url"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["confirm-create-item"].isEnabled)
        link.tap(); link.typeText("https://example.com/manual")
        let notes = app.textViews["new-item-notes"]
        notes.tap(); notes.typeText("Synthetic first paragraph.\n\nSecond paragraph stays intact.")
        capture(app, "reader-create-link-notes")
        activate(app.buttons["confirm-create-item"])
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 5))
        activate(firstRow(app))
        app.swipeUp()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Notes'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["edit-notes"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["notes-preview"].label.contains("Second paragraph"))
        for _ in 0..<5 {
            if app.buttons["edit-notes"].isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(app.buttons["edit-notes"].isHittable)
        activate(app.buttons["edit-notes"])
        let editor = app.textViews["notes-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap(); editor.typeText("\n\nAn additional synthetic note.")
        capture(app, "reader-notes-editor")
        activate(app.buttons["save-notes"])
        XCTAssertTrue(app.buttons["edit-notes"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["notes-preview"].label.contains("additional synthetic note"))
        XCTAssertTrue(app.buttons["mark-read-button"].exists, "Editing notes keeps the item unread")
        activate(app.buttons["Close reader"])
        showUnreadTexts(app)
        create.tap()
        let text = app.textViews["new-text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap(); text.typeText("Synthetic manual text\n\nOne item with two paragraphs.")
        notes.tap(); notes.typeText("Notes for the synthetic text.")
        capture(app, "reader-create-text-notes")
        activate(app.buttons["confirm-create-item"])
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-row-'")).count, 1)
        activate(firstRow(app))
        app.swipeUp()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Notes'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["text-content"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["text-content"].label.contains("One item with two paragraphs."))
        XCTAssertTrue(app.staticTexts["notes-preview"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["notes-preview"].label, "Notes for the synthetic text.")
        capture(app, "reader-manual-text-detail")
        activate(app.buttons["edit-notes"])
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap(); editor.typeText(" Unsaved draft")
        activate(app.buttons["Cancel"])
        XCTAssertTrue(app.buttons["edit-notes"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["notes-preview"].label, "Notes for the synthetic text.")
    }
#endif

    func testReaderContentAppearsAndCanRefresh() {
        let app = launch()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        openReader(app, row: firstRow(app))
        XCTAssertTrue(surface(app).buttons["open-original-button"].waitForExistence(timeout: 5))
        let download = surface(app).buttons["download-now-button"]
        XCTAssertTrue(download.waitForExistence(timeout: 5), "Opening an existing link does not fetch it")
        activate(download)
        let article = surface(app).webViews.firstMatch
        XCTAssertTrue(article.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(savedArticle(in: surface(app)).waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(surface(app).buttons["mark-read-button"].exists, "Viewing an article must leave its decision unread")
        capture(app, "reader-ready")
        app.swipeUp()
        capture(app, "reader-scrolled")
        app.swipeDown()
        let refresh = refreshSavedCopy(in: app)
        XCTAssertTrue(refresh.waitForExistence(timeout: 5))
        activate(refresh)
        XCTAssertTrue(article.waitForExistence(timeout: 8))
        XCTAssertTrue(surface(app).buttons["mark-read-button"].exists)
        capture(app, "reader-refreshed")
    }
    func testReaderUnavailableKeepsDecisionsAvailable() {
        let app = launch(["--reader-unavailable"])
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        openReader(app, row: firstRow(app))
        let download = surface(app).buttons["download-now-button"]
        XCTAssertTrue(download.waitForExistence(timeout: 5), app.debugDescription)
        activate(download)
        XCTAssertTrue(surface(app).staticTexts.matching(NSPredicate(format: "label CONTAINS 'unavailable' OR value CONTAINS 'unavailable'")).firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(download.exists, "An unavailable source keeps an explicit retry action")
        XCTAssertTrue(surface(app).buttons["open-original-button"].exists)
        XCTAssertTrue(surface(app).buttons["mark-read-button"].isEnabled)
        capture(app, "reader-unavailable")
    }
    func testReaderFailedRefreshRetainsBody() {
        let app = launch(["--reader-refresh-failure"])
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        openReader(app, row: firstRow(app))
        let download = surface(app).buttons["download-now-button"]
        XCTAssertTrue(download.waitForExistence(timeout: 5))
        activate(download)
        XCTAssertTrue(surface(app).webViews.firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        activate(refreshSavedCopy(in: app))
        // The fixture refresh fails and enters a delayed retry. The existing
        // article must stay readable during that retry, without a live fallback.
        XCTAssertTrue(surface(app).webViews.firstMatch.exists)
        XCTAssertTrue(surface(app).buttons["mark-read-button"].exists)
        XCTAssertTrue(savedArticle(in: surface(app)).waitForExistence(timeout: 10))
        capture(app, "reader-refresh-failure")
    }
    func testReaderCachedArticleSurvivesRelaunch() {
        let app = launch()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        let originalID = firstRow(app).identifier
        openReader(app, row: firstRow(app))
        let download = surface(app).buttons["download-now-button"]
        XCTAssertTrue(download.waitForExistence(timeout: 5))
        activate(download)
        XCTAssertTrue(surface(app).webViews.firstMatch.waitForExistence(timeout: 12))
        XCTAssertTrue(savedArticle(in: surface(app)).waitForExistence(timeout: 10))
        app.terminate()
        // On iPhone this makes a fresh service refuse a download; the saved body must still render.
        app.launchArguments += ["--reader-unavailable"]
        app.launch()
#if os(macOS)
        app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
#endif
        XCTAssertTrue(surface(app).buttons[originalID].waitForExistence(timeout: 8))
        openReader(app, row: surface(app).buttons[originalID])
        XCTAssertTrue(surface(app).webViews.firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(surface(app).buttons["mark-read-button"].exists)
        XCTAssertFalse(surface(app).buttons["download-now-button"].exists)
        XCTAssertTrue(savedArticle(in: surface(app)).waitForExistence(timeout: 10))
        capture(app, "reader-cached-relaunch")
    }
    func testDownloadControlsKeepFixtureReadingDecision() {
        let app = launch()
        let library = surface(app)
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        let originalID = row.identifier
        let storage = library.descendants(matching: .any).matching(identifier: "download-storage").firstMatch
        let bulk = library.descendants(matching: .any).matching(identifier: "download-all-button").firstMatch
#if os(macOS)
        app.buttons["collection-status-button"].click()
        app.buttons["status-downloads-section"].click()
#endif
        XCTAssertTrue(storage.waitForExistence(timeout: 5))
        XCTAssertTrue(bulk.exists)
#if os(macOS)
        app.typeKey(.escape, modifierFlags: [])
#endif
        openReader(app, row: row)
        XCTAssertTrue(library.buttons["download-now-button"].waitForExistence(timeout: 5),
                      "Existing fixture links should wait for an explicit download")
        capture(app, "reader-download-absent")
        activate(library.buttons["download-now-button"])
        guard savedArticle(in: library).waitForExistence(timeout: 15) else {
            XCTFail("Explicit fixture download did not render the saved article: \(app.debugDescription)")
            return
        }
        XCTAssertTrue(library.buttons["mark-read-button"].exists)
        capture(app, "reader-download-saved")
#if os(iOS)
        activate(library.buttons["Reader actions"])
        let remove = library.buttons["remove-download-button"]
#else
        activate(library.menuButtons["reader-more-actions"])
        let remove = app.menuItems["remove-download-button"]
#endif
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        activate(remove)
        XCTAssertTrue(library.buttons["download-now-button"].waitForExistence(timeout: 8))
        XCTAssertTrue(library.buttons["mark-read-button"].exists)
        capture(app, "reader-download-removed")
#if os(iOS)
        activate(library.buttons["Close reader"])
#endif
        XCTAssertTrue(library.buttons[originalID].waitForExistence(timeout: 5),
                      "Removing the copy keeps the unread library item")
#if os(macOS)
        app.buttons["collection-status-button"].click()
        app.buttons["status-downloads-section"].click()
#endif
        activate(bulk)
        let allSaved = library.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == 'download-storage' AND (label CONTAINS '5 links' OR value CONTAINS '5 links' OR value CONTAINS '5 saved copies')"
        )).firstMatch
        XCTAssertTrue(allSaved.waitForExistence(timeout: 15), "Bulk download should include the History fixture link")
#if os(macOS)
        app.typeKey(.escape, modifierFlags: [])
#endif
        openReader(app, row: library.buttons[originalID])
        XCTAssertTrue(savedArticle(in: library).waitForExistence(timeout: 10),
                      "Reopening after bulk should show the saved copy")
        capture(app, "reader-download-bulk")
    }
    func testUndoAndDismiss() {
        let app = launch()
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        let originalID = row.identifier
        activate(row)
        let dismiss = dismissControl(in: app)
        XCTAssertTrue(dismiss.waitForExistence(timeout: 5))
        activate(dismiss)
        XCTAssertTrue(surface(app).buttons["undo-button"].waitForExistence(timeout: 5))
        XCTAssertFalse(surface(app).buttons[originalID].exists)
        activate(surface(app).buttons["undo-button"])
        XCTAssertTrue(surface(app).buttons[originalID].waitForExistence(timeout: 5))
        capture(app, "Undo restored unread")
    }
    func testHistoryRestore() {
        let app = launch()
        let row = firstRow(app)
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        let originalID = row.identifier
        activate(row)
        XCTAssertTrue(surface(app).buttons["mark-read-button"].waitForExistence(timeout: 5))
        activate(surface(app).buttons["mark-read-button"])
        XCTAssertTrue(surface(app).buttons["undo-button"].waitForExistence(timeout: 5))
        showHistory(app)
        XCTAssertTrue(surface(app).buttons[originalID].waitForExistence(timeout: 8))
        capture(app, "Searchable history")
        activate(surface(app).buttons[originalID])
        XCTAssertTrue(surface(app).buttons["restore-button"].waitForExistence(timeout: 5))
        activate(surface(app).buttons["restore-button"])
        XCTAssertTrue(surface(app).buttons[originalID].waitForNonExistence(timeout: 5))
    }
    func testSearchEmptyState() {
        let app = launch()
#if os(macOS)
        app.buttons["quick-find"].click()
        let search = app.textFields["quick-find-query"]
#else
        let search = app.searchFields.firstMatch
#endif
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap(); search.typeText("no such link")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == 'No matches' OR value == 'No matches'")).firstMatch.waitForExistence(timeout: 5))
#if os(macOS)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(firstRow(app).isHittable)
#else
        capture(app, "Empty search")
#endif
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
        XCTAssertTrue(surface(app).staticTexts.matching(NSPredicate(format: "label == 'All caught up' OR value == 'All caught up'")).firstMatch.waitForExistence(timeout: 8))
        capture(app, "Empty links")
        showUnreadTexts(app)
        XCTAssertTrue(surface(app).staticTexts.matching(NSPredicate(format: "label == 'All caught up' OR value == 'All caught up'")).firstMatch.waitForExistence(timeout: 5))
        capture(app, "Empty texts")
    }
#if os(iOS)
    func testLargeTextDetailAndSheetDismissal() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--demo", "--root", "/tmp/lrqa-\(UUID().uuidString)", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        capture(app, "Large text library")
        activate(firstRow(app))
        XCTAssertTrue(surface(app).buttons["open-original-button"].waitForExistence(timeout: 5))
        // The native sheet is scrollable at accessibility text sizes.
        app.swipeUp()
        capture(app, "Large text detail")
        let close = surface(app).buttons["Close reader"]
        XCTAssertTrue(close.isHittable, "Close must remain in the toolbar after scrolling")
        close.tap()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 5))
    }
#endif

    private func refreshSavedCopy(in app: XCUIApplication) -> XCUIElement {
#if os(iOS)
        activate(surface(app).buttons["Reader actions"])
        return surface(app).buttons["content-refresh-button"]
#else
        let direct = surface(app).buttons["content-refresh-button"]
        if direct.exists { return direct }
        activate(surface(app).menuButtons["reader-more-actions"])
        return app.menuItems["content-refresh-button"]
#endif
    }

    private func dismissControl(in app: XCUIApplication) -> XCUIElement {
#if os(macOS)
        let direct = surface(app).buttons["dismiss-button"]
        if direct.exists { return direct }
        activate(surface(app).menuButtons["reader-more-actions"])
        return app.menuItems["dismiss-button"]
#else
        return surface(app).buttons["dismiss-button"]
#endif
    }
}
