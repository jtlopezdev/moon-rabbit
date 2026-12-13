// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    func testCancelClipboardRequestsWithEscapeAndReturn() throws {
        let board = NSPasteboard.withUniqueName()
        addTeardownBlock { @MainActor in board.releaseGlobally() }
        XCTAssertTrue(board.setString("dummy\n", forType: .string))
        let changeCount = board.changeCount
        let app = try launchFixture(script: consentScript, clipboardName: board.name.rawValue)
        expectTerminalOutput("fixture ready", in: app)
        for (index, key) in [XCUIKeyboardKey.escape, .return].enumerated() {
            app.typeKey("v", modifierFlags: .command)
            try decline("Paste this text?", action: "Paste", with: key, in: app)
            expectTerminalOutput("paste cancelled \(index)", in: app)
            app.typeText("query\n")
            try decline(
                "Let this session read the clipboard?", action: "Allow Once", with: key, in: app)
            expectTerminalOutput("read cancelled \(index)", in: app)
            XCTAssertEqual(board.changeCount, changeCount)
        }
        try audit(app)
    }

    @MainActor
    private func decline(
        _ message: String, action: String, with key: XCUIKeyboardKey, in app: XCUIApplication
    ) throws {
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertTrue(sheet.staticTexts[message].exists)
        XCTAssertTrue(sheet.buttons[action].isEnabled && sheet.buttons["Cancel"].isEnabled)
        try auditSheet(sheet, in: app)
        app.typeKey(key, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        app.typeText("x\n")
    }

    // Never echo a clipboard response. The terminal would interpret the escape sequence.
    private var consentScript: String {
        #"""
        /bin/stty -echo || exit 1
        printf '\033]0;Accessibility fixture\007fixture ready\n'
        for round in 0 1; do
            IFS= read -r line && [ "$line" = x ] || exit 2
            printf 'paste cancelled %s\n' "$round"
            IFS= read -r line && [ "$line" = query ] || exit 3
            printf '\033]52;p;?\033\\'
            IFS= read -r line && [ "$line" = x ] || exit 4
            printf 'read cancelled %s\n' "$round"
        done
        IFS= read -r finish
        """#
    }
}
