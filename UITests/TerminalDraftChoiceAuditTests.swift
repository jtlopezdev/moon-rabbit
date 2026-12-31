// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    func testTabFromTheQuestionCanInspectTheExactAndQueuedPrompts() throws {
        let (app, board, _) = try launchPairedReader()
        let before = board.changeCount
        try askAboutTwoLines(in: app, keyboard: true)
        let prompt = app.tabForward(3).press(.space).textViews["Exact prompt for agent"].appeared()
        let approved = try XCTUnwrap(prompt.value as? String)
        app.press(.escape).switchSharingFocus().press(.return).shown(app.buttons["Insert Draft"])
        app.press(.space).output("exact paste 1")

        app.switchSharingFocus().type("Later").tabForward(4).press(.space)
        let earlier = app.textViews["Last pasted prompt"].appeared()
        XCTAssertEqual(earlier.value as? String, approved)
        XCTAssertEqual(app.textFields["Question for agent"].value as? String, "Later")
        XCTAssertFalse(app.buttons["Insert Draft"].exists)
        XCTAssertEqual(board.changeCount, before)
    }

    func testReviewAndInsertWithKeyboardLeaveSubmissionToTheCLI() throws {
        let (app, board, gate) = try launchPairedReader(gated: true)
        let before = board.changeCount
        try askAboutTwoLines(in: app, keyboard: true)

        let insert = app.buttons["Insert Draft"]
        let help = app.staticTexts["Space to insert. Escape to edit."]
        app.press(.return).shown(insert)
        XCTAssertTrue(help.exists)
        app.press(.return)
        XCTAssertTrue(insert.exists)
        app.press(.escape).gone(insert)
        XCTAssertEqual(app.textFields["Question for agent"].value as? String, "Why?")
        app.press(.tab)
        XCTAssertFalse(insert.exists)
        app.press(.space).shown(insert)
        XCTAssertTrue(help.exists)
        try audit(app)
        app.press(.space).output("exact paste 1")
        XCTAssertFalse(app.buttons["Insert Draft"].exists)
        XCTAssertEqual(board.changeCount, before)
        let submitted = app.textViews.matching(NSPredicate(format: "value CONTAINS 'submitted'"))
        XCTAssertEqual(submitted.count, 0)
        app.press(.return).output("submitted 1")
        try Data().write(to: gate, options: .atomic)
        app.output("timeout line")
    }

    func testChoosingAPaneInsideTheDraftKeepsTheQuestion() throws {
        let (app, board, _) = try launchPairedReader()
        app.splitWindow()
        app.focusOtherPane()
        let before = board.changeCount
        let size = app.windows["Accessibility fixture"].frame.size
        app.selectSharedText("cache miss")
        let question = app.askAboutSelection().textFields["Question for agent"].appeared()
        app.typeText("Why?")
        try chooseTheRightPane(in: app)
        XCTAssertEqual(app.windows["Accessibility fixture"].frame.size, size)
        XCTAssertEqual(question.value as? String, "Why?")
        app.type("x").expectValue(question, "Why?x")
        XCTAssertFalse(app.buttons["Insert Draft"].exists)
        app.press(.return).shown(app.buttons["Insert Draft"])
        XCTAssertEqual(board.changeCount, before)
        try audit(app)
    }

    func auditQuestionThroughEscape(in app: XCUIApplication, expected: String = "Why?") throws {
        // A plain AppKit text field also reports a transient parent mismatch
        // while the shared editor is attached. Check the field in its owning
        // window now, then audit the full tree with the same draft still open.
        let draft = app.windows.containing(.textView, identifier: "Shared selection").element
        let fields = draft.textFields.matching(identifier: "Question for agent")
        XCTAssertEqual(fields.count, 1)
        XCTAssertTrue(fields.element.isHittable)
        XCTAssertEqual(fields.element.value as? String, expected)
        try audit(app, for: .all.subtracting(.parentChild))
        app.press(.escape).expectValue(fields.element, expected)
        try audit(app)
    }

    private func chooseTheRightPane(in app: XCUIApplication) throws {
        let review = app.buttons["Review Draft in Right Pane"]
        let insert = app.buttons["Insert Draft"]
        XCTAssertFalse(review.exists || insert.exists)
        XCTAssertTrue(app.buttons["Copy for Agent"].isHittable)
        let destination = app.descendants(matching: .any)["Draft destination"]
        XCTAssertTrue(destination.isHittable)
        XCTAssertTrue(app.descendants(matching: .any)["Selection actions"].isHittable)
        try auditQuestionThroughEscape(in: app)
        app.clickOn(app.textFields["Question for agent"]).press(.rightArrow, .command).clickOn(
            destination)
        XCTAssertFalse(app.menuItems["Disconnect"].exists)
        app.menuItems["Right pane"].click()
        XCTAssertTrue(review.waitForExistence(timeout: 5) && review.isHittable)
        XCTAssertEqual(app.textViews["Shared selection"].value as? String, "cache miss")
        XCTAssertEqual(app.textViews.matching(identifier: "Terminal").count, 2)
        XCTAssertFalse(insert.exists)
        XCTAssertTrue(app.buttons["Copy for Agent"].isHittable)
    }
}
