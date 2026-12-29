// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    func testRenameSheetReturnsToTheTerminalAfterEscapeAndReturn() throws {
        let app = try launchFixture()
        try editName(in: app, endingWith: .escape)
        expectCenteredTitle("Accessibility fixture", in: app)
        try audit(app)
        app.typeText("preserved\n")
        expectTerminalOutput("fixture received preserved", in: app)

        try editName(in: app, endingWith: .return)
        expectCenteredTitle("Review", in: app)
        app.typeText("renamed\n")
        expectTerminalOutput("fixture received renamed", in: app)
        try expectReplies(["preserved", "renamed"], in: app.textViews.element)
        try audit(app)
    }

    @MainActor
    private func editName(in app: XCUIApplication, endingWith key: XCUIKeyboardKey) throws {
        let menu = app.menuBars.menuBarItems["Window"]
        menu.click()
        menu.menuItems["Rename Tab…"].click()
        try finishRename(in: app, endingWith: key)
    }

    @MainActor
    private func finishRename(in app: XCUIApplication, endingWith key: XCUIKeyboardKey) throws {
        let sheet = app.sheets.firstMatch
        let field = sheet.textFields["Tab name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Accessibility fixture")
        let explanation = "Leave the name blank to use the automatic title."
        XCTAssertTrue(sheet.staticTexts[explanation].exists)
        XCTAssertTrue(sheet.buttons["Rename"].isEnabled)
        XCTAssertTrue(sheet.buttons["Cancel"].isEnabled)
        app.typeKey("a", modifierFlags: .command)
        app.typeText("Review")
        XCTAssertEqual(field.value as? String, "Review")
        try auditSheet(
            sheet, in: app,
            verifying: SheetLabels(macOS27: ["Rename Tab", explanation], tahoe: ["Rename Tab"]))
        app.typeKey(key, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testRightClickRenamesOnlyTheClickedBackgroundTab() throws {
        let app = try launchFixture()
        app.typeKey("t", modifierFlags: .command)
        let tabs = app.tabGroups.firstMatch.tabs
        let first = tabs.element(boundBy: 0)
        let second = tabs.element(boundBy: 1)
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        expectTerminalOutput("review target 314159", in: app)
        XCTAssertEqual((first.value as? NSNumber)?.boolValue, false)
        first.rightClick()
        let menu = app.menus.containing(.menuItem, identifier: "Close Tab").firstMatch
        XCTAssertTrue(menu.menuItems["Move Tab to New Window"].exists)
        XCTAssertEqual((first.value as? NSNumber)?.boolValue, false)
        menu.menuItems["Rename Tab…"].click()
        try finishRename(in: app, endingWith: .return)
        XCTAssertEqual((first.value as? NSNumber)?.boolValue, true)
        expectCenteredTitle("Review", in: app)
        second.click()
        expectCenteredTitle("Accessibility fixture", in: app)
    }
}
