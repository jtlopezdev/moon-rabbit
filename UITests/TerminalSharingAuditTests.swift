// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    func testAskFromKeptTextPreservesSearchAndTheNextKey() throws {
        let (app, board) = try launchEngineFixture()
        let before = board.changeCount
        let kept = app.type("after").keepVisibleText().windows["Kept Visible Text"].appeared()
        app.find().type("314159").press(.return).askAboutSelection()
        let draft = app.windows.containing(.textView, identifier: "Shared selection").element
            .appeared()
        XCTAssertEqual(draft.textViews["Shared selection"].value as? String, "314159")
        app.typeText("Why?")
        try auditQuestionThroughEscape(in: app)
        XCTAssertEqual(board.changeCount, before)

        let original = draft.buttons["Show in Kept Text"]
        XCTAssertTrue(original.isHittable)
        app.clickOn(original).expectValue(kept.searchFields["Find in kept text"], "314159")
        let text = try XCTUnwrap(kept.textViews["Kept visible text"].value as? String)
        XCTAssertTrue(text.contains("review target 314159"))
        app.copySelection()
        XCTAssertEqual(board.string(forType: .string), "314159")
        app.close().gone(kept)
        XCTAssertTrue(draft.exists)
        try app.submit(" reader", expecting: "after reader").verify(
            replies: ["after reader"], from: draft.textViews["Terminal"])
    }

    func testSharedSelectionQuestionCopyAndReveal() throws {
        let (app, board) = try launchEngineFixture()
        let before = board.changeCount
        app.selectSharedText("314159")
        app.buttons["Ask About Selection"].click()
        let reader = app.windows.containing(.textView, identifier: "Shared selection").element
            .appeared()
        let question = reader.textFields["Question for agent"]
        XCTAssertTrue(question.exists)
        app.type("Why?").expectValue(question, "Why?")
        XCTAssertEqual(reader.textViews["Shared selection"].value as? String, "314159")
        XCTAssertTrue(reader.buttons["Copy for Agent"].isHittable)
        XCTAssertTrue(reader.buttons["Show in Terminal"].isHittable)
        XCTAssertEqual(board.changeCount, before)
        app.press(.return, .command).shown(reader.staticTexts["Prompt copied"])
        let citation = try sharedCitation(on: board)
        app.press(.escape)
        try inspectSharedPrompt(in: reader, app: app, board: board)
        app.clickOn(reader.buttons["Show in Terminal"]).copySelection()
        XCTAssertEqual(board.string(forType: .string), "314159")
        try checkSharedCitation(citation, in: app, reader: reader, board: board)
    }

    private func inspectSharedPrompt(
        in reader: XCUIElement, app: XCUIApplication, board: NSPasteboard
    ) throws {
        let terminal = reader.textViews["Terminal"]
        let excerpt = reader.textViews["Shared selection"]
        XCTAssertTrue(terminal.exists && excerpt.exists)
        XCTAssertLessThanOrEqual(terminal.frame.maxX, excerpt.frame.minX)
        let disclosure = reader.buttons["Exact prompt"]
        disclosure.click()
        let prompt = reader.textViews["Exact prompt for agent"].appeared()
        XCTAssertEqual(prompt.value as? String, board.string(forType: .string))
        try audit(app)
        disclosure.click()
        XCTAssertFalse(prompt.exists)
    }

    private func sharedCitation(on board: NSPasteboard) throws -> String {
        let prompt = try XCTUnwrap(board.string(forType: .string))
        XCTAssertTrue(prompt.hasPrefix("Question\nWhy?\n\n"))
        XCTAssertTrue(prompt.hasSuffix("\n\n1 | 314159"))
        XCTAssertFalse(prompt.contains("review target"))
        let range = try XCTUnwrap(
            prompt.range(of: #"MR[0-9A-F]{8}:1"#, options: .regularExpression))
        return String(prompt[range])
    }

    private func checkSharedCitation(
        _ citation: String, in app: XCUIApplication, reader: XCUIElement, board: NSPasteboard
    ) throws {
        let before = board.changeCount
        app.submit(citation)
        XCTAssertEqual(reader.textViews["Shared selection"].value as? String, "314159")
        app.selectSharedText(citation)
        let show = app.buttons["Show line 1"]
        XCTAssertTrue(show.waitForExistence(timeout: 5) && show.isHittable)
        show.click()
        reader.staticTexts["Showing line 1"].appeared()
        app.press(.escape).shown(show)
        app.press("r", [.command, .shift]).expectValue(
            reader.textFields["Question for agent"], "Why?")
        XCTAssertEqual(board.changeCount, before)
        app.copySelection()
        XCTAssertGreaterThan(board.changeCount, before)
        XCTAssertEqual(board.string(forType: .string), "314159")
        app.close().gone(app.textViews["Shared selection"])
        XCTAssertTrue(app.textViews["Terminal"].exists)
        try app.verify(replies: [citation])
        try audit(app)
    }
}
