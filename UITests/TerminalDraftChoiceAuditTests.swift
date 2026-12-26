// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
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
        XCTAssertEqual(app.textViews["Shared selection"].value as? String, "cache miss")
        XCTAssertEqual(app.textViews.matching(identifier: "Terminal").count, 2)
        XCTAssertEqual(board.changeCount, before)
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
        // The field editor is shared by AppKit. Check the named field during
        // editing, then audit the full hierarchy of the same open draft.
        let field = app.textFields["Question for agent"]
        XCTAssertEqual(field.value as? String, "Why?")
        try audit(app, for: .all.subtracting(.parentChild))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual(field.value as? String, "Why?")
        try audit(app)
        destination.click()
        XCTAssertFalse(app.menuItems["Disconnect"].exists)
        app.menuItems["Right pane"].click()
        XCTAssertTrue(review.waitForExistence(timeout: 5) && review.isHittable)
        XCTAssertFalse(insert.exists)
        XCTAssertTrue(app.buttons["Copy for Agent"].isHittable)
    }
}
