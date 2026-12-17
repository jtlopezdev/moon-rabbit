// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    func testDismissingFindReturnsTypingToTheOriginalSplitPane() throws {
        let app = try launchFixture()
        splitWindow(app)
        let left = app.textViews.element(boundBy: 0)
        let right = app.textViews.element(boundBy: 1)
        XCTAssertLessThan(left.frame.maxX, right.frame.minX)
        try replaceUnmatchedQuery(in: app, beside: left)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.searchFields["Find in Terminal"].waitForNonExistence(timeout: 5))
        app.typeText("after find\n")
        expectTerminalOutput("fixture received after find", in: app)
        try expectReplies(["after find"], in: right)
        try expectReplies([], in: left)

        // Flush any partial input that leaked to the other shell during Find.
        app.typeKey("o", modifierFlags: [.command, .shift])
        app.typeText("left\n")
        expectTerminalOutput("fixture received left", in: app)
        try expectReplies(["left"], in: left)
        try expectReplies(["after find"], in: right)
    }

    @MainActor
    private func replaceUnmatchedQuery(in app: XCUIApplication, beside left: XCUIElement) throws {
        let name = try XCTUnwrap(app.launchEnvironment["MOON_RABBIT_AUDIT_FIND"])
        let board = NSPasteboard(name: NSPasteboard.Name(name))
        app.typeKey("f", modifierFlags: .command)
        let search = app.searchFields["Find in Terminal"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertLessThan(left.frame.maxX, search.frame.minX)
        app.typeText("zzzz")
        XCTAssertEqual(search.value as? String, "zzzz")
        XCTAssertTrue(app.staticTexts["No matches"].waitForExistence(timeout: 5))
        app.typeKey("a", modifierFlags: .command)
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["No matches"].exists)
        app.typeText("oo")
        XCTAssertEqual(search.value as? String, "oo")
        XCTAssertEqual(board.string(forType: .string), "oo")
    }

    @MainActor
    func testSwitchAndClosePanesFromTheKeyboard() throws {
        let app = try launchFixture()
        app.typeText("left pane\n")
        expectTerminalOutput("fixture received left pane", in: app)
        splitWindow(app)
        app.typeText("right pane\n")
        expectTerminalOutput("fixture received right pane", in: app)
        let left = app.textViews.element(boundBy: 0)
        let right = app.textViews.element(boundBy: 1)
        XCTAssertLessThan(left.frame.maxX, right.frame.minX)
        try expectReplies(["left pane"], in: left)
        try expectReplies(["right pane"], in: right)

        app.typeKey("o", modifierFlags: [.command, .shift])
        app.typeText("back\n")
        expectTerminalOutput("fixture received back", in: app)
        try expectReplies(["left pane", "back"], in: left)
        try expectReplies(["right pane"], in: right)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(right.waitForNonExistence(timeout: 5))
        app.typeText("surviving pane\n")
        expectTerminalOutput("fixture received surviving pane", in: app)
        try expectReplies(["right pane", "surviving pane"], in: app.textViews.element)
    }

    @MainActor
    func testJumpToWaitingTabClearsItsBadgeAfterAcknowledgement() throws {
        let app = try launchFixture()
        app.typeText("blocked\n")
        expectTerminalOutput("input requested", in: app)
        app.typeKey("t", modifierFlags: .command)
        let tabs = app.tabGroups.firstMatch.tabs
        let first = tabs.element(boundBy: 0)
        let badge = first.images["Needs Input"]
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        app.typeText("other\n")
        expectTerminalOutput("fixture received other", in: app)
        XCTAssertEqual((first.value as? NSNumber)?.boolValue, false)

        app.typeKey("u", modifierFlags: [.command, .shift])
        expectTerminalOutput("input requested", in: app)
        XCTAssertEqual((first.value as? NSNumber)?.boolValue, true)
        acknowledgeRequest(in: app, badge: badge)
        XCTAssertEqual(tabs.count, 2)
        XCTAssertEqual((first.value as? NSNumber)?.boolValue, true)
        XCTAssertEqual(first.images.count, 0)
        expectCenteredTitle("Accessibility fixture", in: app)
        app.typeText("reply\n")
        expectTerminalOutput("fixture received reply", in: app)
        try expectReplies(["reply"], in: app.textViews.element)
        try verifyOtherTab(in: app)
    }

    @MainActor
    private func acknowledgeRequest(in app: XCUIApplication, badge: XCUIElement) {
        XCTAssertTrue(badge.exists)
        app.typeText("idle")
        expectTerminalOutput("idle", in: app)
        XCTAssertTrue(badge.exists)
        app.typeKey(.return, modifierFlags: [])
        expectTerminalOutput("input acknowledged", in: app)
        XCTAssertTrue(badge.waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func verifyOtherTab(in app: XCUIApplication) throws {
        app.typeKey("2", modifierFlags: .command)
        expectTerminalOutput("fixture received other", in: app)
        let pane = app.textViews.element
        let output = try XCTUnwrap(pane.value as? String)
        XCTAssertFalse(output.contains("input acknowledged") || output.contains("idle"))
        try expectReplies(["other"], in: pane)
    }

    @MainActor
    func testEscapeFromCloseConfirmationPreservesWaitingInput() throws {
        let app = try launchWaitingTerminal()
        app.typeKey("w", modifierFlags: .command)
        let sheet = try closeConfirmation(in: app)
        app.typeKey(.escape, modifierFlags: [])
        try expectCancelledClose(of: sheet, in: app)
    }

    @MainActor
    func testReleaseOutsideCloseKeepsTheTerminalAndItsInput() throws {
        let app = try launchWaitingTerminal()
        let close = app.windows.firstMatch.buttons[XCUIIdentifierCloseWindow]
        let middle = CGVector(dx: 0.5, dy: 0.5)
        XCTAssertTrue(close.isHittable)
        close.coordinate(withNormalizedOffset: middle).click(
            forDuration: 0.2,
            thenDragTo: app.textViews.element.coordinate(withNormalizedOffset: middle))
        XCTAssertFalse(app.sheets.firstMatch.exists)
        expectCenteredTitle("Accessibility fixture – Needs Input", in: app)

        close.click()
        let sheet = try closeConfirmation(in: app)
        let confirm = sheet.buttons["Close"]
        let cancel = sheet.buttons["Cancel"]
        confirm.coordinate(withNormalizedOffset: middle).click(
            forDuration: 0.2, thenDragTo: cancel.coordinate(withNormalizedOffset: middle))
        XCTAssertTrue(sheet.exists && cancel.isHittable)
        cancel.click()
        try expectCancelledClose(of: sheet, in: app)
    }

    @MainActor
    private func launchWaitingTerminal() throws -> XCUIApplication {
        let app = try launchFixture()
        app.typeText("blocked\n")
        expectTerminalOutput("input requested", in: app)
        app.typeText("cancel")
        expectTerminalOutput("cancel", in: app)
        expectCenteredTitle("Accessibility fixture – Needs Input", in: app)
        return app
    }

    @MainActor
    private func closeConfirmation(in app: XCUIApplication) throws -> XCUIElement {
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertTrue(sheet.staticTexts["Close this terminal?"].exists)
        XCTAssertTrue(sheet.staticTexts["A command may still be running in this session."].exists)
        XCTAssertTrue(sheet.buttons["Close"].isEnabled)
        XCTAssertTrue(sheet.buttons["Cancel"].isEnabled)
        try auditSheet(sheet, in: app)
        return sheet
    }

    @MainActor
    private func expectCancelledClose(of sheet: XCUIElement, in app: XCUIApplication) throws {
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        expectCenteredTitle("Accessibility fixture – Needs Input", in: app)
        try audit(app)
        app.typeText("led\n")
        expectTerminalOutput("fixture received cancelled", in: app)
        try expectReplies(["cancelled"], in: app.textViews.element)
    }

    @MainActor
    func expectReplies(_ commands: [String], in pane: XCUIElement) throws {
        let text = try XCTUnwrap(pane.value as? String)
        let responses = text.components(separatedBy: "\n").filter {
            $0.hasPrefix("fixture received ")
        }
        XCTAssertEqual(responses, commands.map { "fixture received " + $0 })
    }
}

extension TerminalAccessibilityAuditTests {
    @MainActor
    func testRenameSheetReturnsToTheTerminalAfterEscapeAndReturn() throws {
        let app = try launchFixture()
        try editName(in: app, endingWith: .escape)
        expectCenteredTitle("Accessibility fixture", in: app)
        try audit(app)
        app.typeText("preserved\n")
        expectTerminalOutput("fixture received preserved", in: app)

        try editName(in: app, endingWith: .return)
        expectCenteredTitle("Review", in: app)
        app.typeText("renamed\n")
        expectTerminalOutput("fixture received renamed", in: app)
        try expectReplies(["preserved", "renamed"], in: app.textViews.element)
        try audit(app)
    }

    @MainActor
    private func editName(in app: XCUIApplication, endingWith key: XCUIKeyboardKey) throws {
        let menu = app.menuBars.menuBarItems["Window"]
        menu.click()
        menu.menuItems["Rename Tab…"].click()
        let sheet = app.sheets.firstMatch
        let field = sheet.textFields["Tab name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Accessibility fixture")
        XCTAssertTrue(sheet.staticTexts["Leave the name blank to use the automatic title."].exists)
        XCTAssertTrue(sheet.buttons["Rename"].isEnabled)
        XCTAssertTrue(sheet.buttons["Cancel"].isEnabled)
        app.typeKey("a", modifierFlags: .command)
        app.typeText("Review")
        XCTAssertEqual(field.value as? String, "Review")
        try auditSheet(sheet, in: app)
        app.typeKey(key, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }
}
