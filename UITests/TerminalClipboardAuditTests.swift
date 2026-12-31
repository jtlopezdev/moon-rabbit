// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    func testCancelClipboardRequestsWithEscapeAndReturn() throws {
        let board = privatePasteboard(containing: "dummy\n")
        let changeCount = board.changeCount
        let app = try launchFixture(script: consentScript, clipboard: board).output("fixture ready")
        for (index, key) in [XCUIKeyboardKey.escape, .return].enumerated() {
            app.press("v", .command)
            try decline("Paste this text?", action: "Paste", with: key, in: app)
            try checkNextKey("paste \(index)", in: app)
            XCTAssertEqual(board.changeCount, changeCount)
            app.typeText("query\n")
            try decline(
                "Let this session read the clipboard?", action: "Allow Once", with: key, in: app)
            try checkNextKey("read \(index)", in: app)
            XCTAssertEqual(board.changeCount, changeCount)
        }
        try audit(app)
    }

    private func decline(
        _ message: String, action: String, with key: XCUIKeyboardKey, in app: XCUIApplication
    ) throws {
        let sheet = app.sheets.firstMatch.appeared()
        XCTAssertTrue(sheet.staticTexts[message].exists)
        XCTAssertTrue(sheet.buttons[action].isEnabled && sheet.buttons["Cancel"].isEnabled)
        let read = "Let this session read the clipboard?"
        try auditSheet(sheet, in: app, verifying: SheetLabels(tahoe: message == read ? [read] : []))
        app.press(key).gone(sheet)
    }

    private func checkNextKey(_ step: String, in app: XCUIApplication) throws {
        let first = "\(step) received x"
        let last = "\(step) cancelled"
        let terminal = app.textViews.firstMatch
        let before = try XCTUnwrap(terminal.value as? String)
        XCTAssertFalse(before.contains("unexpected input") || before.contains(first), step)
        app.press("x")
        let pressed = try expectReply(first, in: app)
        XCTAssertFalse(pressed.contains(last), "Premature Return after \(step)")
        app.press(.return)
        _ = try expectReply(last, in: app)
    }

    private func expectReply(_ expected: String, in app: XCUIApplication) throws -> String {
        let predicate = NSPredicate(
            format: "value CONTAINS %@ OR value CONTAINS 'unexpected input'", expected)
        let match = app.textViews.matching(predicate).firstMatch
        XCTAssertTrue(match.exists || match.waitForExistence(timeout: 5), "Missing \(expected)")
        let reply = try XCTUnwrap(match.value as? String)
        XCTAssertFalse(reply.contains("unexpected input"), "Extra input before \(expected)")
        XCTAssertTrue(reply.contains(expected), "Lost \(expected)")
        return reply
    }
}

// Observe the first byte before sending Return. On failure leave only a
// marker available for the audit. Never echo an OSC 52 response.
private let consentScript = #"""
    /bin/stty -icanon -echo min 1 time 0 || exit 1
    printf '\033]0;Accessibility fixture\007fixture ready\n'
    unexpected() {
        printf 'unexpected input at %s\n' "$1"
        while IFS= read -r unused; do :; done
        exit 2
    }
    check_cancelled() {
        local key rest
        IFS= read -r -k 1 -u 0 key && [[ "$key" == x ]] || unexpected key
        printf '%s %s received x\n' "$1" "$round"
        IFS= read -r rest && [[ -z "$rest" ]] || unexpected Return
        printf '%s %s cancelled\n' "$1" "$round"
    }
    for round in 0 1; do
        check_cancelled paste
        IFS= read -r line && [[ "$line" == query ]] || unexpected query
        printf '\033]52;p;?\033\\'
        check_cancelled read
    done
    IFS= read -r finish
    """#
