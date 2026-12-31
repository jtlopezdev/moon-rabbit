// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

extension TerminalAccessibilityAuditTests {
    func testInsertFilePathsWithoutDragging() throws {
        let app = try launchFixture()
        app.menuBars.menuBarItems["Edit"].choose("Insert File Paths…")
        let sheet = app.sheets.firstMatch.appeared()
        sheet.buttons["Insert"].appeared()
        app.press("g", [.command, .shift]).type("/bin/ls")
        app.press(.return).press(.return).gone(sheet).output("'/bin/ls'")
        app.submit("x", expecting: "'/bin/ls'x")
    }
}
