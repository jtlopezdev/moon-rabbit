// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    func testCopyActivityControlsAndKeyboardFocus() throws {
        let app = try launchFixture(.copyActivity)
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
    func testCopyWritesALiteralSpaceAtTheMargin() throws {
        let (app, board) = try selectMarginSpace(literal: true)
        let before = board.changeCount
        app.typeKey("c", modifierFlags: .command)
        XCTAssertFalse(app.sheets.firstMatch.exists)
        let after = board.changeCount
        XCTAssertNotEqual(after, before)
        XCTAssertEqual(board.string(forType: .string), " ")
        try checkInputAndCopyTotals(in: app, accepted: 1, empty: 0)
        XCTAssertEqual(board.changeCount, after)
        XCTAssertEqual(board.string(forType: .string), " ")
    }

    @MainActor
    func testCopyPreservesTheClipboardAtAnEmptyMargin() throws {
        let (app, board) = try selectMarginSpace(literal: false)
        let before = board.changeCount
        app.typeKey("c", modifierFlags: .command)
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertTrue(sheet.staticTexts["Nothing Copied"].exists)
        let message = "The selection has no text to copy. The clipboard is unchanged."
        XCTAssertTrue(sheet.staticTexts[message].exists)
        XCTAssertTrue(sheet.buttons["OK"].isEnabled)
        XCTAssertEqual(board.changeCount, before)
        XCTAssertEqual(board.string(forType: .string), "sentinel")
        try auditSheet(sheet, in: app)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        try checkInputAndCopyTotals(in: app, accepted: 0, empty: 1)
        XCTAssertEqual(board.changeCount, before)
        XCTAssertEqual(board.string(forType: .string), "sentinel")
    }

    @MainActor
    private func selectMarginSpace(literal: Bool) throws -> (XCUIApplication, NSPasteboard) {
        // Place C one cell before the edge. A wide glyph wraps, leaving an unprinted
        // cell that Find matches as a space even after A replaces the wide glyph.
        let suffix = literal ? "C A" : #"C界\rA"#
        let script = #"""
            /bin/stty -echo || exit 1
            printf '\033]0;Accessibility fixture\007'
            IFS= read -r ready && [[ -z "$ready" ]] || exit 2
            size=$(/bin/stty size) || exit 3
            width=${size##* }
            printf '%0*d\#(suffix)' "$((width - 2))" 0
            IFS= read -r reply && printf '\nfixture received %s\n' "$reply"
            IFS= read -r finish
            """#
        let board = NSPasteboard.withUniqueName()
        addTeardownBlock { @MainActor in board.releaseGlobally() }
        XCTAssertTrue(board.setString("sentinel", forType: .string))
        let before = board.changeCount
        let app = try launchFixture(
            .copyActivity, script: script, clipboardName: board.name.rawValue)
        // A scroller change during launch can clip the right margin after the child prints.
        app.typeKey(.return, modifierFlags: [])
        expectTerminalOutput(literal ? "C A" : "CA", in: app)
        let name = try XCTUnwrap(app.launchEnvironment["MOON_RABBIT_AUDIT_FIND"])
        let find = NSPasteboard(name: NSPasteboard.Name(name))
        XCTAssertTrue(find.setString(" ", forType: .string))
        app.typeKey("g", modifierFlags: [.command, .shift])
        XCTAssertEqual(board.changeCount, before)
        return (app, board)
    }

    @MainActor
    private func checkInputAndCopyTotals(in app: XCUIApplication, accepted: Int, empty: Int) throws
    {
        // Verify terminal focus before another sheet has a chance to restore it.
        app.typeText("after copy\n")
        expectTerminalOutput("fixture received after copy", in: app)
        try openActivity(in: app, paused: false, accepted: accepted, empty: empty)
        let sheet = app.sheets.firstMatch
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        try expectReplies(["after copy"], in: app.textViews.element)
        try audit(app)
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
        XCTAssertTrue(sheet.staticTexts[paused ? "Counting is paused" : "Counting is on"].exists)
        XCTAssertTrue(sheet.buttons[paused ? "Resume Counting" : "Pause Counting"].isEnabled)
        XCTAssertTrue(sheet.buttons["Reset Counts"].isEnabled)
        XCTAssertTrue(sheet.buttons["Done"].isEnabled)
        let totals = """
            Writes accepted  \(accepted)
            No selection  0
            Empty selection  \(empty)
            Writes failed  0
            """
        let values = sheet.staticTexts.allElementsBoundByIndex.compactMap { $0.value as? String }
        let lines = values.flatMap { $0.split(separator: "\n") }
        for line in totals.split(separator: "\n") {
            XCTAssertTrue(lines.contains(line), "Missing activity text: \(line)")
        }
        // Identify the body by its exact totals even when the introductory copy changes.
        var labels: Set<String> = paused ? [] : ["Counting is on"]
        if let body = values.first(where: { $0.hasSuffix("\n\n" + totals) }) {
            labels.insert(body)
        }
        try auditSheet(sheet, in: app, verifying: labels)
    }
}
