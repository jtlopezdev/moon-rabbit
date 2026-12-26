// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    func testTabFromTheQuestionCanInspectTheExactAndQueuedPrompts() throws {
        let gate = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let board = NSPasteboard.withUniqueName()
        addTeardownBlock { @MainActor in board.releaseGlobally() }
        let app = try launchFixture(
            .copyActivity, script: pairedReader(gate), clipboardName: board.name.rawValue)
        let before = board.changeCount
        try askAboutTwoLines(in: app, keyboard: true)
        for _ in 0..<3 { app.typeKey(.tab, modifierFlags: []) }
        app.typeKey(.space, modifierFlags: [])
        let prompt = app.textViews["Exact prompt for agent"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        let approved = try XCTUnwrap(prompt.value as? String)
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey("a", modifierFlags: [.command, .option])
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.buttons["Insert Draft"].waitForExistence(timeout: 5))
        app.typeKey(.space, modifierFlags: [])
        expectTerminalOutput("exact paste 1", in: app)
        try inspectEarlierVersion(in: app, approved: approved)
        XCTAssertEqual(board.changeCount, before)
    }

    @MainActor
    private func inspectEarlierVersion(in app: XCUIApplication, approved: String) throws {
        app.typeKey("a", modifierFlags: [.command, .option])
        app.typeText("Later")
        for _ in 0..<4 { app.typeKey(.tab, modifierFlags: []) }
        app.typeKey(.space, modifierFlags: [])
        let earlier = app.textViews["Last pasted prompt"]
        XCTAssertTrue(earlier.waitForExistence(timeout: 5))
        XCTAssertEqual(earlier.value as? String, approved)
        XCTAssertEqual(app.textFields["Question for agent"].value as? String, "Later")
        XCTAssertFalse(app.buttons["Insert Draft"].exists)
    }

    @MainActor
    func testReviewAndInsertWithKeyboardLeaveSubmissionToTheCLI() throws {
        let gate = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: gate) }
        let board = NSPasteboard.withUniqueName()
        addTeardownBlock { @MainActor in board.releaseGlobally() }
        let app = try launchFixture(
            .copyActivity, script: pairedReader(gate), clipboardName: board.name.rawValue)
        let before = board.changeCount
        try askAboutTwoLines(in: app, keyboard: true)
        try checkFocusedReview(in: app)
        app.typeKey(.space, modifierFlags: [])
        expectTerminalOutput("exact paste 1", in: app)
        XCTAssertFalse(app.buttons["Insert Draft"].exists)
        XCTAssertEqual(board.changeCount, before)
        let submitted = app.textViews.matching(NSPredicate(format: "value CONTAINS 'submitted'"))
        XCTAssertEqual(submitted.count, 0)
        app.typeKey(.return, modifierFlags: [])
        expectTerminalOutput("submitted 1", in: app)
        try Data().write(to: gate, options: .atomic)
        expectTerminalOutput("timeout line", in: app)
    }

    @MainActor
    private func checkFocusedReview(in app: XCUIApplication) throws {
        let insert = app.buttons["Insert Draft"]
        let help = app.staticTexts["Space to insert. Escape to edit."]
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(insert.waitForExistence(timeout: 5))
        XCTAssertTrue(help.exists)
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(insert.exists)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(insert.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Question for agent"].value as? String, "Why?")
        app.typeKey(.tab, modifierFlags: [])
        XCTAssertFalse(insert.exists)
        app.typeKey(.space, modifierFlags: [])
        XCTAssertTrue(insert.waitForExistence(timeout: 5))
        XCTAssertTrue(help.exists)
        try audit(app)
    }

    @MainActor
    func testChoosingAPaneInsideTheDraftKeepsTheQuestion() throws {
        let gate = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let board = NSPasteboard.withUniqueName()
        addTeardownBlock { @MainActor in board.releaseGlobally() }
        let app = try launchFixture(
            .copyActivity, script: pairedReader(gate), clipboardName: board.name.rawValue)
        splitWindow(app)
        app.typeKey("o", modifierFlags: [.command, .shift])
        let before = board.changeCount
        let size = app.windows["Accessibility fixture"].frame.size
        selectSharedText("cache miss", in: app)
        app.typeKey("a", modifierFlags: [.command, .shift])
        let question = app.textFields["Question for agent"]
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        app.typeText("Why?")
        try chooseTheRightPane(in: app)
        XCTAssertEqual(app.windows["Accessibility fixture"].frame.size, size)
        XCTAssertEqual(question.value as? String, "Why?")
        app.typeText("x")
        XCTAssertEqual(question.value as? String, "Why?x")
        XCTAssertFalse(app.buttons["Insert Draft"].exists)
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.buttons["Insert Draft"].waitForExistence(timeout: 5))
        XCTAssertEqual(board.changeCount, before)
        try audit(app)
    }

    @MainActor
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
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual(fields.element.value as? String, expected)
        try audit(app)
    }

    @MainActor
    private func chooseTheRightPane(in app: XCUIApplication) throws {
        let review = app.buttons["Review Draft in Right Pane"]
        let insert = app.buttons["Insert Draft"]
        XCTAssertFalse(review.exists || insert.exists)
        XCTAssertTrue(app.buttons["Copy for Agent"].isHittable)
        let destination = app.descendants(matching: .any)["Draft destination"]
        XCTAssertTrue(destination.isHittable)
        XCTAssertTrue(app.descendants(matching: .any)["Selection actions"].isHittable)
        try auditQuestionThroughEscape(in: app)
        app.textFields["Question for agent"].click()
        app.typeKey(.rightArrow, modifierFlags: .command)
        destination.click()
        XCTAssertFalse(app.menuItems["Disconnect"].exists)
        app.menuItems["Right pane"].click()
        XCTAssertTrue(review.waitForExistence(timeout: 5) && review.isHittable)
        XCTAssertEqual(app.textViews["Shared selection"].value as? String, "cache miss")
        XCTAssertEqual(app.textViews.matching(identifier: "Terminal").count, 2)
        XCTAssertFalse(insert.exists)
        XCTAssertTrue(app.buttons["Copy for Agent"].isHittable)
    }
}
