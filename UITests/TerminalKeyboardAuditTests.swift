// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    func testFindSwitchCloseAndReturnToLive() throws {
        let app = try launchFixture(script: scrollbackScript).output("latest line")
        app.splitWindow()
        let left = app.textViews.element(boundBy: 0)
        let right = app.textViews.element(boundBy: 1)
        XCTAssertLessThan(left.frame.maxX, right.frame.minX)
        try replaceUnmatchedQuery(in: app, beside: left)
        app.press(.escape).gone(app.searchFields["Find in Terminal"])
        try app.submit("after find").verify(replies: ["after find"], from: right)
        try app.verify(replies: [], from: left)

        // Flush any partial input that leaked to the other shell during Find.
        try app.focusOtherPane().submit("left").verify(replies: ["left"], from: left)
        try app.verify(replies: ["after find"], from: right)

        app.close().gone(right)
        try app.submit("surviving pane").verify(replies: ["after find", "surviving pane"])

        let search = app.openFind()
        app.selectAll().type("archive").press(.escape).gone(search).output("archive marker")

        app.menuBars.menuBarItems["View"].choose("Return to Live")
        app.output("latest line")
        try app.submit("resumed").verify(replies: ["after find", "surviving pane", "resumed"])
    }

    private func replaceUnmatchedQuery(in app: XCUIApplication, beside left: XCUIElement) throws {
        let name = try XCTUnwrap(app.launchEnvironment["MOON_RABBIT_AUDIT_FIND"])
        let board = NSPasteboard(name: NSPasteboard.Name(name))
        let search = app.openFind()
        XCTAssertLessThan(left.frame.maxX, search.frame.minX)
        app.type("zzzz").expectValue(search, "zzzz").staticTexts["No matches"].appeared()
        app.selectAll().press(.return)
        XCTAssertTrue(app.staticTexts["No matches"].exists)
        app.type("oo").expectValue(search, "oo")
        XCTAssertEqual(board.string(forType: .string), "oo")
    }

    func testJumpToWaitingTabClearsItsBadgeAfterAcknowledgement() throws {
        let app = try launchBlockedTerminal()
        let tabs = app.newTab().tabGroups.firstMatch.tabs
        let first = tabs.element(boundBy: 0)
        let badge = first.images["Needs Input"].appeared()
        app.submit("other")
        XCTAssertEqual((first.value as? NSNumber)?.boolValue, false)

        app.jumpToNextNeedsInput().output("input requested")
        XCTAssertEqual((first.value as? NSNumber)?.boolValue, true)

        XCTAssertTrue(badge.exists)
        app.type("idle").output("idle")
        XCTAssertTrue(badge.exists)
        app.press(.return).output("input acknowledged").gone(badge)
        XCTAssertEqual(tabs.count, 2)
        XCTAssertEqual((first.value as? NSNumber)?.boolValue, true)
        XCTAssertEqual(first.images.count, 0)
        app.expectCenteredTitle("Accessibility fixture")
        try app.submit("reply").verify(replies: ["reply"])
        try verifyOtherTab(in: app)
    }

    private func verifyOtherTab(in app: XCUIApplication) throws {
        let pane = app.press("2", .command).output("fixture received other").textViews.element
        let output = try XCTUnwrap(pane.value as? String)
        XCTAssertFalse(output.contains("input acknowledged") || output.contains("idle"))
        try app.verify(replies: ["other"], from: pane)
    }

    func testEscapeAndReleaseOutsideClosePreserveWaitingInput() throws {
        let app = try launchBlockedTerminal()
        app.type("cancel").output("cancel")
        app.expectCenteredTitle("Accessibility fixture – Needs Input")
        app.close()
        let sheet = try closeConfirmation(in: app)
        app.press(.escape)
        try expectCancelledClose(of: sheet, in: app)
        try app.submit("led", expecting: "cancelled").verify(replies: ["cancelled"])

        // A distinct reply prevents the first cancellation from satisfying the next wait.
        app.type("preser").output("preser")
        try releaseOutsideClose(in: app)
        try app.submit("ved", expecting: "preserved").verify(replies: ["cancelled", "preserved"])
    }

    private func releaseOutsideClose(in app: XCUIApplication) throws {
        let close = app.windows.firstMatch.buttons[XCUIIdentifierCloseWindow]
        XCTAssertTrue(close.isHittable || close.wait(for: \.isHittable, toEqual: true, timeout: 5))
        close.centerPoint.click(forDuration: 0.2, thenDragTo: app.textViews.element.centerPoint)
        XCTAssertFalse(app.sheets.firstMatch.exists)
        app.expectCenteredTitle("Accessibility fixture – Needs Input")

        close.click()
        let sheet = try closeConfirmation(in: app)
        let confirm = sheet.buttons["Close"]
        let cancel = sheet.buttons["Cancel"]
        confirm.centerPoint.click(forDuration: 0.2, thenDragTo: cancel.centerPoint)
        XCTAssertTrue(sheet.exists && cancel.isHittable)
        cancel.click()
        try expectCancelledClose(of: sheet, in: app)
    }

    private func closeConfirmation(in app: XCUIApplication) throws -> XCUIElement {
        let sheet = app.sheets.firstMatch.appeared()
        XCTAssertTrue(sheet.staticTexts["Close this terminal?"].exists)
        let detail = "A command may still be running in this session."
        XCTAssertTrue(sheet.staticTexts[detail].exists)
        XCTAssertTrue(sheet.buttons["Close"].isEnabled)
        XCTAssertTrue(sheet.buttons["Cancel"].isEnabled)
        try auditSheet(sheet, in: app, verifying: SheetLabels(tahoe: [detail]))
        return sheet
    }

    private func expectCancelledClose(of sheet: XCUIElement, in app: XCUIApplication) throws {
        app.gone(sheet)
        app.expectCenteredTitle("Accessibility fixture – Needs Input")
        try audit(app)
    }
}

private let scrollbackScript = #"""
    /bin/stty -echo || exit 1
    printf '\033]0;Accessibility fixture\007archive marker\n'
    /usr/bin/jot 140
    printf 'latest line\n'
    while IFS= read -r command; do printf 'fixture received %s\n' "$command"; done
    """#
