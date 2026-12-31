// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    func testCopyActivityControlsAndKeyboardFocus() throws {
        let app = try launchFixture()
        try resumeCounting(in: app)
        let sheet = app.sheets.firstMatch
        try openActivity(in: app, paused: false)
        app.clickOn(sheet.buttons["Pause Counting"]).gone(sheet)
        try openActivity(in: app, paused: true)
        app.press(.return).gone(sheet)
        try openActivity(in: app, paused: true)
        app.clickOn(sheet.buttons["Resume Counting"]).gone(sheet)
        try openActivity(in: app, paused: false)
        app.press(.escape).gone(sheet).submit("activity")
        try audit(app)
    }

    func testCopyAtTheMarginPreservesTheLastWriteAcrossAnEmptySelection() throws {
        let board = privatePasteboard(containing: "sentinel")
        let before = board.changeCount
        let app = try launchFixture(script: marginScript, clipboard: board)
        try resumeCounting(in: app)
        // Wait for the scroller to settle before the child measures the margin.
        app.press(.return).output("C A")
        let name = try XCTUnwrap(app.launchEnvironment["MOON_RABBIT_AUDIT_FIND"])
        let find = NSPasteboard(name: NSPasteboard.Name(name))
        XCTAssertTrue(find.setString(" ", forType: .string))
        app.press("g", [.command, .shift])
        XCTAssertEqual(board.changeCount, before)
        app.copySelection()
        XCTAssertFalse(app.sheets.firstMatch.exists)
        let after = board.changeCount
        XCTAssertNotEqual(after, before)
        XCTAssertEqual(board.string(forType: .string), " ")
        try copyEmptyMargin(in: app, board: board, change: after)
        XCTAssertEqual(board.changeCount, after)
        XCTAssertEqual(board.string(forType: .string), " ")
    }

    private func copyEmptyMargin(in app: XCUIApplication, board: NSPasteboard, change: Int) throws {
        try app.type("after space\n").output("CA").verify(replies: ["after space"])
        app.press("g", [.command, .shift])
        XCTAssertEqual(board.changeCount, change)
        let sheet = app.copySelection().sheets.firstMatch.appeared()
        XCTAssertTrue(sheet.staticTexts["Nothing Copied"].exists)
        let message = "The selection has no text to copy. The clipboard is unchanged."
        XCTAssertTrue(sheet.staticTexts[message].exists)
        XCTAssertTrue(sheet.buttons["OK"].isEnabled)
        XCTAssertEqual(board.changeCount, change)
        XCTAssertEqual(board.string(forType: .string), " ")
        try auditSheet(
            sheet, in: app, verifying: SheetLabels(macOS27: ["Nothing Copied"], tahoe: [message]))
        app.press(.escape).gone(sheet)

        // Verify terminal focus before another sheet has a chance to restore it.
        app.submit("after gap")
        try openActivity(in: app, paused: false, accepted: 1, empty: 1)
        let reportSheet = app.sheets.firstMatch
        app.press(.return).gone(reportSheet)
        try app.verify(replies: ["after space", "after gap"])
        try audit(app)
    }

    private func resumeCounting(in app: XCUIApplication) throws {
        let sheet = app.sheets.firstMatch
        try openActivity(in: app, paused: true)
        app.clickOn(sheet.buttons["Resume Counting"]).gone(sheet)
    }

    private func openActivity(
        in app: XCUIApplication, paused: Bool, accepted: Int = 0, empty: Int = 0
    ) throws {
        app.menuBars.menuBarItems.element(boundBy: 1).choose("Copy Activity…")
        let sheet = app.sheets.firstMatch.appeared()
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

// A wide glyph wraps, leaving a gap that Find matches as a space even after A
// replaces the glyph. Keep the preceding literal space on the private board.
private let marginScript = #"""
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
