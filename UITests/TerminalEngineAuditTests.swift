// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    private func checkKeptSelection(in app: XCUIApplication, board: NSPasteboard) throws {
        let before = board.changeCount
        let field = openFind(in: app)
        app.typeText("314159")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        let edit = app.menuBars.menuBarItems["Edit"]
        edit.click()
        edit.menuItems["Keep Selection"].click()
        let reader = app.windows["Kept Selection"]
        XCTAssertTrue(reader.waitForExistence(timeout: 5))
        let text = reader.textViews["Kept selection"]
        XCTAssertEqual(text.value as? String, "314159")
        let wrap = reader.checkBoxes["Wrap lines"]
        XCTAssertEqual(wrap.value as? Int, 1)
        wrap.click()
        XCTAssertEqual(wrap.value as? Int, 0)
        try audit(app)
        app.typeKey("l", modifierFlags: [.option, .command])
        XCTAssertEqual(wrap.value as? Int, 1)
        XCTAssertEqual(text.value as? String, "314159")
        XCTAssertEqual(board.changeCount, before)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(reader.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testEngineActivitySnapshotAndRecordingControls() throws {
        let (app, board) = try launchEngineFixture()
        let before = board.changeCount
        try resumeAfterUnrecordedAction(in: app)
        app.typeKey("k", modifierFlags: [.command, .shift])
        try closeReader(in: app)
        let sheet = try openEngineActivity(in: app, paused: false)
        let snapshot = try XCTUnwrap(sheet.textViews["Engine activity snapshot"].value as? String)
        XCTAssertTrue(snapshot.contains("keepVisibleText"))
        XCTAssertTrue(snapshot.contains("retained"))
        XCTAssertFalse(snapshot.contains("review target"))
        XCTAssertEqual(board.changeCount, before)
        sheet.buttons["Copy Events"].click()
        let message = sheet.staticTexts["Events copied as tab-separated text."]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        let report = try XCTUnwrap(board.string(forType: .string))
        let rows = report.components(separatedBy: "\n")
        XCTAssertEqual(rows.first, "sequence\taction\toutcome\tduration_us")
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows.last?.hasPrefix("1\tkeepVisibleText\tretained\t") == true)
        try checkRecordingControls(in: app, sheet: sheet)
        XCTAssertEqual(board.string(forType: .string), report)
    }

    @MainActor
    func testKeptSelectionAndVisibleTextPreserveFocusAndClipboard() throws {
        let (app, board) = try launchEngineFixture()
        try checkKeptSelection(in: app, board: board)
        let edit = app.menuBars.menuBarItems["Edit"]
        edit.click()
        edit.menuItems["Keep Visible Text"].click()
        let reader = app.windows["Kept Visible Text"]
        XCTAssertTrue(reader.waitForExistence(timeout: 5))
        let text = reader.textViews["Kept visible text"]
        let value = try XCTUnwrap(text.value as? String)
        XCTAssertTrue(value.contains("review target 314159"))
        XCTAssertTrue(reader.buttons["Previous"].isEnabled)
        XCTAssertTrue(reader.buttons["Next"].isEnabled)
        try audit(app)
        try checkKeptTextSearch(in: app, reader: reader, board: board)
        XCTAssertEqual(text.value as? String, value)
        try closeReader(in: app)
        app.typeText("after reader\n")
        expectTerminalOutput("fixture received after reader", in: app)
        try expectReplies(["after reader"], in: app.textViews.element)
        try audit(app)
    }

    @MainActor
    func launchEngineFixture() throws -> (XCUIApplication, NSPasteboard) {
        let board = NSPasteboard.withUniqueName()
        addTeardownBlock { @MainActor in board.releaseGlobally() }
        XCTAssertTrue(board.setString("sentinel", forType: .string))
        let app = try launchFixture(clipboardName: board.name.rawValue)
        expectTerminalOutput("review target 314159", in: app)
        return (app, board)
    }

    @MainActor
    private func closeReader(in app: XCUIApplication) throws {
        let reader = app.windows["Kept Visible Text"]
        XCTAssertTrue(reader.waitForExistence(timeout: 5))
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(reader.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.windows["Accessibility fixture"].exists)
    }

    @MainActor
    private func checkKeptTextSearch(
        in app: XCUIApplication, reader: XCUIElement, board: NSPasteboard
    ) throws {
        let search = reader.searchFields["Find in kept text"]
        app.typeKey("f", modifierFlags: .command)
        app.typeText("314159")
        XCTAssertEqual(search.value as? String, "314159")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertEqual(board.string(forType: .string), "sentinel")
        app.typeKey("c", modifierFlags: .command)
        XCTAssertEqual(board.string(forType: .string), "314159")
        app.typeKey("f", modifierFlags: .command)
        app.typeText("absent")
        XCTAssertEqual(search.value as? String, "absent")
        reader.buttons["Previous"].click()
        XCTAssertTrue(reader.staticTexts["No matches"].waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        try audit(app)
    }

    @MainActor
    private func openEngineActivity(in app: XCUIApplication, paused: Bool) throws -> XCUIElement {
        let menu = app.menuBars.menuBarItems.element(boundBy: 1)
        menu.click()
        let item = menu.menuItems["Engine Activity…"]
        XCTAssertTrue(item.isEnabled)
        item.click()
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertTrue(sheet.staticTexts["Engine Activity"].exists)
        XCTAssertTrue(sheet.buttons[paused ? "Resume Recording" : "Pause Recording"].isEnabled)
        XCTAssertTrue(sheet.buttons["Done"].isEnabled)
        XCTAssertTrue(sheet.buttons["Clear Events"].isEnabled)
        XCTAssertTrue(sheet.textViews["Engine activity snapshot"].exists)
        try auditSheet(sheet, in: app)
        return sheet
    }

    @MainActor
    private func resumeAfterUnrecordedAction(in app: XCUIApplication) throws {
        app.typeKey("k", modifierFlags: [.command, .shift])
        try closeReader(in: app)
        let sheet = try openEngineActivity(in: app, paused: true)
        let value = sheet.textViews["Engine activity snapshot"].value as? String
        XCTAssertEqual(value, "No recorded events.")
        XCTAssertFalse(sheet.buttons["Copy Events"].isEnabled)
        sheet.buttons["Resume Recording"].click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func checkRecordingControls(in app: XCUIApplication, sheet: XCUIElement) throws {
        sheet.buttons["Pause Recording"].click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        _ = try openEngineActivity(in: app, paused: true)
        sheet.buttons["Clear Events"].click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        app.typeKey("k", modifierFlags: [.command, .shift])
        try closeReader(in: app)
        _ = try openEngineActivity(in: app, paused: true)
        let value = sheet.textViews["Engine activity snapshot"].value as? String
        XCTAssertEqual(value, "No recorded events.")
        XCTAssertFalse(sheet.buttons["Copy Events"].isEnabled)
        sheet.buttons["Resume Recording"].click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        _ = try openEngineActivity(in: app, paused: false)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        app.typeText("after activity\n")
        expectTerminalOutput("fixture received after activity", in: app)
        try expectReplies(["after activity"], in: app.textViews.element)
        try audit(app)
    }
}
