// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    func testInsertFilePathsWithoutDragging() throws {
        let app = try launchFixture()
        let edit = app.menuBars.menuBarItems["Edit"]
        edit.click()
        edit.menuItems["Insert File Paths…"].click()
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        let insert = sheet.buttons["Insert"]
        XCTAssertTrue(insert.waitForExistence(timeout: 5))
        app.typeKey("g", modifierFlags: [.command, .shift])
        app.typeText("/bin/ls")
        app.typeKey(.return, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        expectTerminalOutput("'/bin/ls'", in: app)
        app.typeText("x\n")
        expectTerminalOutput("fixture received '/bin/ls'x", in: app)
    }
}
