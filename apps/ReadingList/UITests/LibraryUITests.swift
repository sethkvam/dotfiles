import XCTest

final class LibraryUITests: XCTestCase {
#if os(macOS)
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
        source.click()
        XCTAssertTrue(app.buttons["mark-read-button"].exists)
        source.press(forDuration: 0.5, thenDragTo: child)
        let undo = app.buttons["undo-button"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(undo.label.contains("Category Assignment"))
        child.click()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        undo.click()
        XCTAssertTrue(source.waitForNonExistence(timeout: 5))
        app.buttons["sidebar-category-Uncategorized"].click()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.press(forDuration: 0.5, thenDragTo: child)
        XCTAssertTrue(source.waitForNonExistence(timeout: 5), "Successful assignment immediately updates Uncategorized")
        app.terminate()
        app.launch()
        XCTAssertTrue(child.waitForExistence(timeout: 8))
        child.click()
        XCTAssertTrue(source.waitForExistence(timeout: 5), "Assignment survives relaunch")
        source.click()
        XCTAssertTrue(app.buttons["mark-read-button"].exists, "Assignment preserves unread status")
        source.press(forDuration: 0.5, thenDragTo: child)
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
        window.buttons["collect-now"].click()
        let status = window.buttons["collection-status-button"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue(status.label.contains("Synthetic library · collection is off"))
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
        batteries.tap()
        XCTAssertTrue(library.staticTexts["text-content"].waitForExistence(timeout: 5))
        XCTAssertTrue(library.buttons["mark-read-button"].exists, "Viewing a text keeps it unread")
        XCTAssertFalse(library.buttons["open-original-button"].exists)
        capture(app, "reader-texts-detail")
#if os(iOS)
        library.buttons["Close text"].tap()
        XCTAssertTrue(library.buttons[originalID].waitForExistence(timeout: 5), "Closing a text keeps it unread")
        library.buttons[originalID].tap()
#endif
        library.buttons["mark-read-button"].tap()
        XCTAssertTrue(library.buttons["undo-button"].waitForExistence(timeout: 5))
        XCTAssertFalse(library.buttons[originalID].exists)
        XCTAssertTrue(library.buttons[siblingID].exists, "The other source line remains unread")
        library.buttons["undo-button"].tap()
        XCTAssertTrue(library.buttons[originalID].waitForExistence(timeout: 5))
        library.buttons[originalID].tap()
        library.buttons["dismiss-button"].tap()
        XCTAssertTrue(library.buttons["undo-button"].waitForExistence(timeout: 5))
        XCTAssertTrue(library.buttons[siblingID].exists)
        showHistory(app)
        XCTAssertTrue(library.buttons[originalID].waitForExistence(timeout: 5))
        XCTAssertFalse(library.buttons[siblingID].exists)
        capture(app, "reader-texts-history")
        library.buttons[originalID].tap()
        XCTAssertTrue(library.buttons["restore-button"].waitForExistence(timeout: 5))
        library.buttons["restore-button"].tap()
        XCTAssertTrue(library.buttons[originalID].waitForNonExistence(timeout: 5))
        showUnreadTexts(app)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
#if os(iOS)
        XCTAssertTrue(library.buttons["undo-button"].exists, "Undo stays available while searching")
        XCTAssertTrue(search.isHittable, "Undo must leave the search control reachable")
        search.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 2) { search.tap() }
#else
        search.tap()
#endif
        search.typeText("batteries")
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
        app.buttons["confirm-create-item"].tap()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 5))
        firstRow(app).tap()
        app.swipeUp()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Notes'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["edit-notes"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["notes-preview"].label.contains("Second paragraph"))
        for _ in 0..<5 {
            if app.buttons["edit-notes"].isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(app.buttons["edit-notes"].isHittable)
        app.buttons["edit-notes"].tap()
        let editor = app.textViews["notes-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap(); editor.typeText("\n\nAn additional synthetic note.")
        capture(app, "reader-notes-editor")
        app.buttons["save-notes"].tap()
        XCTAssertTrue(app.buttons["edit-notes"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["notes-preview"].label.contains("additional synthetic note"))
        XCTAssertTrue(app.buttons["mark-read-button"].exists, "Editing notes keeps the item unread")
        app.buttons["Close reader"].tap()
        showUnreadTexts(app)
        create.tap()
        let text = app.textViews["new-text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap(); text.typeText("Synthetic manual text\n\nOne item with two paragraphs.")
        notes.tap(); notes.typeText("Notes for the synthetic text.")
        capture(app, "reader-create-text-notes")
        app.buttons["confirm-create-item"].tap()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-row-'")).count, 1)
        firstRow(app).tap()
        app.swipeUp()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Notes'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["text-content"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["text-content"].label.contains("One item with two paragraphs."))
        XCTAssertTrue(app.staticTexts["notes-preview"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["notes-preview"].label, "Notes for the synthetic text.")
        capture(app, "reader-manual-text-detail")
        app.buttons["edit-notes"].tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap(); editor.typeText(" Unsaved draft")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["edit-notes"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["notes-preview"].label, "Notes for the synthetic text.")
    }
#endif

    func testReaderContentAppearsAndCanRefresh() {
        let app = launch()
        XCTAssertTrue(firstRow(app).waitForExistence(timeout: 8))
        firstRow(app).tap()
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
        firstRow(app).tap()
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
        firstRow(app).tap()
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
        firstRow(app).tap()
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
        surface(app).buttons[originalID].tap()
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
        XCTAssertTrue(storage.waitForExistence(timeout: 5))
        XCTAssertTrue(bulk.exists)
        row.tap()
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
        library.buttons["Reader actions"].tap()
#endif
        XCTAssertTrue(library.buttons["remove-download-button"].waitForExistence(timeout: 5))
        activate(library.buttons["remove-download-button"])
        XCTAssertTrue(library.buttons["download-now-button"].waitForExistence(timeout: 8))
        XCTAssertTrue(library.buttons["mark-read-button"].exists)
        capture(app, "reader-download-removed")
#if os(iOS)
        library.buttons["Close reader"].tap()
#endif
        XCTAssertTrue(library.buttons[originalID].waitForExistence(timeout: 5),
                      "Removing the copy keeps the unread library item")
        activate(bulk)
        let allSaved = library.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == 'download-storage' AND (label CONTAINS '5 links' OR value CONTAINS '5 links')"
        )).firstMatch
        XCTAssertTrue(allSaved.waitForExistence(timeout: 15), "Bulk download should include the History fixture link")
#if os(macOS)
        library.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'library-row-'")).element(boundBy: 1).tap()
#endif
        library.buttons[originalID].tap()
        XCTAssertTrue(savedArticle(in: library).waitForExistence(timeout: 10),
                      "Reopening after bulk should show the saved copy")
        capture(app, "reader-download-bulk")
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
        XCTAssertTrue(surface(app).staticTexts.matching(NSPredicate(format: "label == 'No matches'")).firstMatch.waitForExistence(timeout: 5))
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
        firstRow(app).tap()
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
        surface(app).buttons["Reader actions"].tap()
#endif
        return surface(app).buttons["content-refresh-button"]
    }
}
