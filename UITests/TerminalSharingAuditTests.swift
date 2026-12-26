// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor
    func testAskFromKeptTextPreservesSearchAndTheNextKey() throws {
        let (app, board) = try launchEngineFixture()
        let before = board.changeCount
        app.typeText("after")
        app.typeKey("k", modifierFlags: [.command, .shift])
        let kept = app.windows["Kept Visible Text"]
        XCTAssertTrue(kept.waitForExistence(timeout: 5))
        app.typeKey("f", modifierFlags: .command)
        app.typeText("314159")
        app.typeKey(.return, modifierFlags: [])
        app.typeKey("a", modifierFlags: [.command, .shift])
        let draft = app.windows.containing(.textView, identifier: "Shared selection").element
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        XCTAssertEqual(draft.textViews["Shared selection"].value as? String, "314159")
        app.typeText("Why?")
        XCTAssertEqual(draft.textFields["Question for agent"].value as? String, "Why?")
        XCTAssertEqual(board.changeCount, before)
        try audit(app)
        app.typeKey(.escape, modifierFlags: [])
        try returnFromKeptText(in: app, draft: draft, kept: kept, board: board)
    }

    @MainActor
    private func returnFromKeptText(
        in app: XCUIApplication, draft: XCUIElement, kept: XCUIElement, board: NSPasteboard
    ) throws {
        let original = draft.buttons["Show in Kept Text"]
        XCTAssertTrue(original.isHittable)
        original.click()
        XCTAssertEqual(kept.searchFields["Find in kept text"].value as? String, "314159")
        let text = try XCTUnwrap(kept.textViews["Kept visible text"].value as? String)
        XCTAssertTrue(text.contains("review target 314159"))
        app.typeKey("c", modifierFlags: .command)
        XCTAssertEqual(board.string(forType: .string), "314159")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(kept.waitForNonExistence(timeout: 5))
        XCTAssertTrue(draft.exists)
        app.typeText(" reader\n")
        expectTerminalOutput("fixture received after reader", in: app)
        try expectReplies(["after reader"], in: draft.textViews["Terminal"])
    }

    @MainActor
    func testSharedSelectionQuestionCopyAndReveal() throws {
        let (app, board) = try launchEngineFixture()
        let before = board.changeCount
        selectSharedText("314159", in: app)
        app.buttons["Ask About Selection"].click()
        let reader = app.windows.containing(.textView, identifier: "Shared selection").element
        XCTAssertTrue(reader.waitForExistence(timeout: 5))
        let question = reader.textFields["Question for agent"]
        XCTAssertTrue(question.exists)
        app.typeText("Why?")
        XCTAssertEqual(question.value as? String, "Why?")
        XCTAssertEqual(reader.textViews["Shared selection"].value as? String, "314159")
        XCTAssertTrue(reader.buttons["Copy for Agent"].isHittable)
        XCTAssertTrue(reader.buttons["Show in Terminal"].isHittable)
        XCTAssertEqual(board.changeCount, before)
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(reader.staticTexts["Prompt copied"].waitForExistence(timeout: 5))
        let citation = try sharedCitation(on: board)
        app.typeKey(.escape, modifierFlags: [])
        try inspectSharedPrompt(in: reader, app: app, board: board)
        reader.buttons["Show in Terminal"].click()
        app.typeKey("c", modifierFlags: .command)
        XCTAssertEqual(board.string(forType: .string), "314159")
        try checkSharedCitation(citation, in: app, reader: reader, board: board)
    }

    @MainActor
    private func inspectSharedPrompt(
        in reader: XCUIElement, app: XCUIApplication, board: NSPasteboard
    ) throws {
        let terminal = reader.textViews["Terminal"]
        let excerpt = reader.textViews["Shared selection"]
        XCTAssertTrue(terminal.exists && excerpt.exists)
        XCTAssertLessThanOrEqual(terminal.frame.maxX, excerpt.frame.minX)
        let disclosure = reader.buttons["Exact prompt"]
        disclosure.click()
        let prompt = reader.textViews["Exact prompt for agent"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertEqual(prompt.value as? String, board.string(forType: .string))
        try audit(app)
        disclosure.click()
        XCTAssertFalse(prompt.exists)
    }

    @MainActor
    func selectSharedText(_ value: String, in app: XCUIApplication) {
        let field = openFind(in: app)
        app.typeKey("a", modifierFlags: .command)
        app.typeText(value)
        XCTAssertEqual(field.value as? String, value)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func sharedCitation(on board: NSPasteboard) throws -> String {
        let prompt = try XCTUnwrap(board.string(forType: .string))
        XCTAssertTrue(prompt.hasPrefix("Question\nWhy?\n\n"))
        XCTAssertTrue(prompt.hasSuffix("\n\n1 | 314159"))
        XCTAssertFalse(prompt.contains("review target"))
        let range = try XCTUnwrap(
            prompt.range(of: #"MR[0-9A-F]{8}:1"#, options: .regularExpression))
        return String(prompt[range])
    }

    @MainActor
    private func checkSharedCitation(
        _ citation: String, in app: XCUIApplication, reader: XCUIElement, board: NSPasteboard
    ) throws {
        let before = board.changeCount
        app.typeText(citation + "\n")
        expectTerminalOutput("fixture received " + citation, in: app)
        XCTAssertEqual(reader.textViews["Shared selection"].value as? String, "314159")
        selectSharedText(citation, in: app)
        let show = app.buttons["Show line 1"]
        XCTAssertTrue(show.waitForExistence(timeout: 5) && show.isHittable)
        show.click()
        let status = reader.staticTexts["Showing line 1"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        app.typeKey("r", modifierFlags: [.command, .shift])
        XCTAssertEqual(reader.textFields["Question for agent"].value as? String, "Why?")
        XCTAssertEqual(board.changeCount, before)
        app.typeKey("c", modifierFlags: .command)
        XCTAssertGreaterThan(board.changeCount, before)
        XCTAssertEqual(board.string(forType: .string), "314159")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(app.textViews["Shared selection"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.textViews["Terminal"].exists)
        try expectReplies([citation], in: app.textViews.element)
        try audit(app)
    }
}
