// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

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
    private func openActivity(in app: XCUIApplication, paused: Bool) throws {
        let menu = app.menuBars.menuBarItems.element(boundBy: 1)
        menu.click()
        menu.menuItems["Copy Activity…"].click()
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertTrue(sheet.staticTexts[paused ? "Counting is paused" : "Counting is on"].exists)
        XCTAssertTrue(sheet.buttons[paused ? "Resume Counting" : "Pause Counting"].isEnabled)
        XCTAssertTrue(sheet.buttons["Reset Counts"].isEnabled)
        XCTAssertTrue(sheet.buttons["Done"].isEnabled)
        try auditSheet(sheet, in: app)
    }
}
