// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

extension TerminalAccessibilityAuditTests {
    func testRenameSheetReturnsToTheTerminalAfterEscapeAndReturn() throws {
        let app = try launchFixture()
        try editName(in: app, endingWith: .escape)
        app.expectCenteredTitle("Accessibility fixture")
        try audit(app)
        app.submit("preserved")

        try editName(in: app, endingWith: .return)
        app.expectCenteredTitle("Review")
        try app.submit("renamed").verify(replies: ["preserved", "renamed"])
        try audit(app)
    }

    private func editName(in app: XCUIApplication, endingWith key: XCUIKeyboardKey) throws {
        app.menuBars.menuBarItems["Window"].choose("Rename Tab…")
        try finishRename(in: app, endingWith: key)
    }

    private func finishRename(in app: XCUIApplication, endingWith key: XCUIKeyboardKey) throws {
        let sheet = app.sheets.firstMatch
        let field = sheet.textFields["Tab name"].appeared()
        XCTAssertEqual(field.value as? String, "Accessibility fixture")
        let explanation = "Leave the name blank to use the automatic title."
        XCTAssertTrue(sheet.staticTexts[explanation].exists)
        XCTAssertTrue(sheet.buttons["Rename"].isEnabled)
        XCTAssertTrue(sheet.buttons["Cancel"].isEnabled)
        app.selectAll().type("Review").expectValue(field, "Review")
        try auditSheet(
            sheet, in: app,
            verifying: SheetLabels(macOS27: ["Rename Tab", explanation], tahoe: ["Rename Tab"]))
        app.press(key).gone(sheet)
    }

    func testRightClickRenamesOnlyTheClickedBackgroundTab() throws {
        let app = try launchFixture()
        let tabs = app.newTab().tabGroups.firstMatch.tabs
        let first = tabs.element(boundBy: 0)
        let second = tabs.element(boundBy: 1).appeared()
        app.output("review target 314159")
        XCTAssertEqual((first.value as? NSNumber)?.boolValue, false)
        first.rightClick()
        let menu = app.menus.containing(.menuItem, identifier: "Close Tab").firstMatch
        XCTAssertTrue(menu.menuItems["Move Tab to New Window"].exists)
        XCTAssertEqual((first.value as? NSNumber)?.boolValue, false)
        menu.menuItems["Rename Tab…"].click()
        try finishRename(in: app, endingWith: .return)
        XCTAssertEqual((first.value as? NSNumber)?.boolValue, true)
        app.expectCenteredTitle("Review")
        second.click()
        app.expectCenteredTitle("Accessibility fixture")
    }
}
