// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    private func checkKeptSelection(in app: XCUIApplication, board: NSPasteboard) throws {
        let before = board.changeCount
        let field = app.openFind()
        app.type("314159").press(.escape).gone(field)
        app.menuBars.menuBarItems["Edit"].choose("Keep Selection")
        let reader = app.windows["Kept Selection"].appeared()
        let text = reader.textViews["Kept selection"]
        XCTAssertEqual(text.value as? String, "314159")
        let wrap = reader.checkBoxes["Wrap lines"]
        XCTAssertEqual(wrap.value as? Int, 1)
        wrap.click()
        XCTAssertEqual(wrap.value as? Int, 0)
        try audit(app)
        app.press("l", [.option, .command])
        XCTAssertEqual(wrap.value as? Int, 1)
        XCTAssertEqual(text.value as? String, "314159")
        XCTAssertEqual(board.changeCount, before)
        app.close().gone(reader)
    }

    func testEngineActivitySnapshotAndRecordingControls() throws {
        let (app, board) = try launchEngineFixture()
        let before = board.changeCount
        let paused = try activityAfterKeepingText(in: app, paused: true)
        resumeEmptyRecording(in: app, sheet: paused)
        let sheet = try activityAfterKeepingText(in: app, paused: false)
        let snapshot = try XCTUnwrap(sheet.textViews["Engine activity snapshot"].value as? String)
        XCTAssertTrue(snapshot.contains("keepVisibleText"))
        XCTAssertTrue(snapshot.contains("retained"))
        XCTAssertFalse(snapshot.contains("review target"))
        XCTAssertEqual(board.changeCount, before)
        sheet.buttons["Copy Events"].click()
        sheet.staticTexts["Events copied as tab-separated text."].appeared()
        let report = try XCTUnwrap(board.string(forType: .string))
        let rows = report.components(separatedBy: "\n")
        XCTAssertEqual(rows.first, "sequence\taction\toutcome\tduration_us")
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows.last?.hasPrefix("1\tkeepVisibleText\tretained\t") == true)
        try checkRecordingControls(in: app, sheet: sheet)
        XCTAssertEqual(board.string(forType: .string), report)
    }

    func testKeptSelectionAndVisibleTextPreserveFocusAndClipboard() throws {
        let (app, board) = try launchEngineFixture()
        try checkKeptSelection(in: app, board: board)
        app.menuBars.menuBarItems["Edit"].choose("Keep Visible Text")
        let reader = app.windows["Kept Visible Text"].appeared()
        let text = reader.textViews["Kept visible text"]
        let value = try XCTUnwrap(text.value as? String)
        XCTAssertTrue(value.contains("review target 314159"))
        XCTAssertTrue(reader.buttons["Previous"].isEnabled)
        XCTAssertTrue(reader.buttons["Next"].isEnabled)
        try audit(app)
        try checkKeptTextSearch(in: app, reader: reader, board: board)
        XCTAssertEqual(text.value as? String, value)
        try closeReader(in: app)
        try app.submit("after reader").verify(replies: ["after reader"])
        try audit(app)
    }

    func launchEngineFixture() throws -> (XCUIApplication, NSPasteboard) {
        let board = privatePasteboard(containing: "sentinel")
        let app = try launchFixture(clipboard: board).output("review target 314159")
        return (app, board)
    }

    private func closeReader(in app: XCUIApplication) throws {
        let reader = app.windows["Kept Visible Text"].appeared()
        app.close().gone(reader)
        XCTAssertTrue(app.windows["Accessibility fixture"].exists)
    }

    private func checkKeptTextSearch(
        in app: XCUIApplication, reader: XCUIElement, board: NSPasteboard
    ) throws {
        let search = reader.searchFields["Find in kept text"]
        app.find().type("314159").expectValue(search, "314159").press(.return)
        XCTAssertEqual(board.string(forType: .string), "sentinel")
        app.copySelection()
        XCTAssertEqual(board.string(forType: .string), "314159")
        app.find().type("absent").expectValue(search, "absent")
        app.clickOn(reader.buttons["Previous"]).shown(reader.staticTexts["No matches"])
        app.press(.escape)
        try audit(app)
    }

    private func openEngineActivity(in app: XCUIApplication, paused: Bool) throws -> XCUIElement {
        let menu = app.menuBars.menuBarItems.element(boundBy: 1)
        menu.click()
        let item = menu.menuItems["Engine Activity…"]
        XCTAssertTrue(item.isEnabled)
        item.click()
        let sheet = app.sheets.firstMatch.appeared()
        XCTAssertTrue(sheet.staticTexts["Engine Activity"].exists)
        XCTAssertTrue(sheet.buttons[paused ? "Resume Recording" : "Pause Recording"].isEnabled)
        XCTAssertTrue(sheet.buttons["Done"].isEnabled)
        XCTAssertTrue(sheet.buttons["Clear Events"].isEnabled)
        XCTAssertTrue(sheet.textViews["Engine activity snapshot"].exists)
        try auditSheet(sheet, in: app)
        return sheet
    }

    private func activityAfterKeepingText(in app: XCUIApplication, paused: Bool) throws
        -> XCUIElement
    {
        app.keepVisibleText()
        try closeReader(in: app)
        return try openEngineActivity(in: app, paused: paused)
    }

    private func resumeEmptyRecording(in app: XCUIApplication, sheet: XCUIElement) {
        let value = sheet.textViews["Engine activity snapshot"].value as? String
        XCTAssertEqual(value, "No recorded events.")
        XCTAssertFalse(sheet.buttons["Copy Events"].isEnabled)
        app.clickOn(sheet.buttons["Resume Recording"]).gone(sheet)
    }

    private func checkRecordingControls(in app: XCUIApplication, sheet: XCUIElement) throws {
        app.clickOn(sheet.buttons["Pause Recording"]).gone(sheet)
        _ = try openEngineActivity(in: app, paused: true)
        app.clickOn(sheet.buttons["Clear Events"]).gone(sheet)
        _ = try activityAfterKeepingText(in: app, paused: true)
        resumeEmptyRecording(in: app, sheet: sheet)
        _ = try openEngineActivity(in: app, paused: false)
        app.press(.escape).gone(sheet)
        try app.submit("after activity").verify(replies: ["after activity"])
        try audit(app)
    }
}
