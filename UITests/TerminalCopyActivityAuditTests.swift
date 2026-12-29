// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    func testCopyActivityControlsAndKeyboardFocus() throws {
        let app = try launchFixture()
        try resumeCounting(in: app)
        let sheet = app.sheets.firstMatch
        try openActivity(in: app, paused: false)
        sheet.buttons["Pause Counting"].click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        try openActivity(in: app, paused: true)
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        try openActivity(in: app, paused: true)
        sheet.buttons["Resume Counting"].click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        try openActivity(in: app, paused: false)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        app.typeText("activity\n")
        expectTerminalOutput("fixture received activity", in: app)
        try audit(app)
    }

    @MainActor
    func testCopyAtTheMarginPreservesTheLastWriteAcrossAnEmptySelection() throws {
        let board = NSPasteboard.withUniqueName()
        addTeardownBlock { @MainActor in board.releaseGlobally() }
        XCTAssertTrue(board.setString("sentinel", forType: .string))
        let before = board.changeCount
        let app = try launchFixture(
            script: marginScript, clipboardName: board.name.rawValue)
        try resumeCounting(in: app)
        // Wait for the scroller to settle before the child measures the margin.
        app.typeKey(.return, modifierFlags: [])
        expectTerminalOutput("C A", in: app)
        let name = try XCTUnwrap(app.launchEnvironment["MOON_RABBIT_AUDIT_FIND"])
        let find = NSPasteboard(name: NSPasteboard.Name(name))
        XCTAssertTrue(find.setString(" ", forType: .string))
        app.typeKey("g", modifierFlags: [.command, .shift])
        XCTAssertEqual(board.changeCount, before)
        app.typeKey("c", modifierFlags: .command)
        XCTAssertFalse(app.sheets.firstMatch.exists)
        let after = board.changeCount
        XCTAssertNotEqual(after, before)
        XCTAssertEqual(board.string(forType: .string), " ")
        try copyEmptyMargin(in: app, board: board, change: after)
        XCTAssertEqual(board.changeCount, after)
        XCTAssertEqual(board.string(forType: .string), " ")
    }

    // A wide glyph wraps, leaving a gap that Find matches as a space even after A
    // replaces the glyph. Keep the preceding literal space on the private board.
    private var marginScript: String {
        #"""
        /bin/stty -echo || exit 1
        printf '\033]0;Accessibility fixture\007'
        IFS= read -r ready && [[ -z "$ready" ]] || exit 2
        size=$(/bin/stty size) || exit 3
        width=${size##* }
        printf '%0*dC A' "$((width - 2))" 0
        # Remove the first match before Find Previous searches for the gap.
        IFS= read -r reply && printf '\033[2J\033[Hfixture received %s\n' "$reply"
        printf '%0*dC界\rA' "$((width - 2))" 0
        IFS= read -r reply && printf '\nfixture received %s\n' "$reply"
        IFS= read -r finish
        """#
    }

    @MainActor
    private func copyEmptyMargin(in app: XCUIApplication, board: NSPasteboard, change: Int) throws {
        app.typeText("after space\n")
        expectTerminalOutput("CA", in: app)
        try expectReplies(["after space"], in: app.textViews.element)
        app.typeKey("g", modifierFlags: [.command, .shift])
        XCTAssertEqual(board.changeCount, change)
        app.typeKey("c", modifierFlags: .command)
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertTrue(sheet.staticTexts["Nothing Copied"].exists)
        let message = "The selection has no text to copy. The clipboard is unchanged."
        XCTAssertTrue(sheet.staticTexts[message].exists)
        XCTAssertTrue(sheet.buttons["OK"].isEnabled)
        XCTAssertEqual(board.changeCount, change)
        XCTAssertEqual(board.string(forType: .string), " ")
        try auditSheet(
            sheet, in: app, verifying: SheetLabels(macOS27: ["Nothing Copied"], tahoe: [message]))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        try checkInputAndCopyTotals(in: app)
    }

    @MainActor
    private func checkInputAndCopyTotals(in app: XCUIApplication) throws {
        // Verify terminal focus before another sheet has a chance to restore it.
        app.typeText("after gap\n")
        expectTerminalOutput("fixture received after gap", in: app)
        try openActivity(in: app, paused: false, accepted: 1, empty: 1)
        let sheet = app.sheets.firstMatch
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        try expectReplies(["after space", "after gap"], in: app.textViews.element)
        try audit(app)
    }

    @MainActor
    private func resumeCounting(in app: XCUIApplication) throws {
        let sheet = app.sheets.firstMatch
        try openActivity(in: app, paused: true)
        sheet.buttons["Resume Counting"].click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func openActivity(
        in app: XCUIApplication, paused: Bool, accepted: Int = 0, empty: Int = 0
    ) throws {
        let menu = app.menuBars.menuBarItems.element(boundBy: 1)
        menu.click()
        menu.menuItems["Copy Activity…"].click()
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        let heading = paused ? "Counting is paused" : "Counting is on"
        XCTAssertTrue(sheet.staticTexts[heading].exists)
        XCTAssertTrue(sheet.buttons[paused ? "Resume Counting" : "Pause Counting"].isEnabled)
        XCTAssertTrue(sheet.buttons["Reset Counts"].isEnabled)
        XCTAssertTrue(sheet.buttons["Done"].isEnabled)
        let body = """
            Live terminal Copy totals as of opening this sheet. Pausing also pauses Engine Activity. Reset Counts keeps its recent events.

            Writes accepted  \(accepted)
            No selection  0
            Empty selection  \(empty)
            Writes failed  0
            """
        let matches = sheet.staticTexts.matching(NSPredicate(format: "value == %@", body))
        XCTAssertEqual(matches.count, 1, "Expected activity text: \(body)")
        let labels = SheetLabels(
            macOS27: paused ? [body] : [heading, body], tahoe: [heading], tahoeCopyReport: body)
        try auditSheet(sheet, in: app, verifying: labels)
    }
}
