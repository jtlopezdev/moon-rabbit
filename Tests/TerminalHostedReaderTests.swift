// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

extension TerminalHostedAccessibilityTests {
    @Test
    func hostedSharedSelectionAtMinimumSize() throws {
        let excerpt = SharedExcerpt(id: "MR12345678", text: "first\nsecond")
        let reader = KeptTextFixture(sharing: excerpt.text)
        defer { reader.close() }
        let board = reader.board
        try #require(board.setString("sentinel", forType: .string))
        let before = HostedPasteboardState(board)
        let host = try AppKitHost(window: reader.window)
        defer { host.close() }
        try host.resize(to: reader.window.contentMinSize)
        try enterSharedQuestion(in: host)
        #expect(HostedPasteboardState(board) == before)
        try host.button("Copy for Agent").press(requiringCenterHit: true)
        #expect(board.string(forType: .string) == excerpt.prompt(question: "Why?"))
        _ = try host.staticText("Prompt copied")
        try host.button("Show in Terminal").press(requiringCenterHit: true)
        let unavailable = "Original unavailable. Showing saved text."
        #expect(try host.staticText(unavailable).textLayout.fitsWithoutClipping)
        #expect(try host.textArea("Shared selection").atLookup.value == excerpt.text)
        try reader.recorder.expectMessages(["Prompt copied", unavailable], in: host)
    }

    private func enterSharedQuestion(in host: AppKitHost) throws {
        let document = try host.textArea("Shared selection")
        try #require(try document.isFocused)
        let field = host.byRole(.textField, name: "Question for agent")
        let hint = try host.staticText("This draft uses your question and selected output.")
        #expect(try hint.textLayout.fitsWithoutClipping)
        #expect(try !hint.overlaps(field.exactlyOne()))
        #expect(try !hint.overlaps(host.button("Show in Terminal")))
        #expect(try !hint.overlaps(host.button("Copy for Agent")))
        let question = try field.exactlyOne()
        try question.focus(requiringCenterHit: true)
        try question.typePrintableASCII("Why!")
        try host.pressKey(.delete)
        try question.typePrintableASCII("?")
        #expect(try field.read().value == "Why?")
        try host.pressKey(.escape)
        #expect(try document.isFocused)
        #expect(try field.read().value == "Why?")
    }

    @Test
    func hostedSharedSelectionReportsCopyFailure() throws {
        let excerpt = SharedExcerpt(id: "MR12345678", text: "first")
        let reader = KeptTextFixture(sharing: excerpt.text, rejectCopy: true)
        defer { reader.close() }
        let host = try AppKitHost(window: reader.window)
        defer { host.close() }
        try host.resize(to: reader.window.contentMinSize)
        try host.button("Copy for Agent").press(requiringCenterHit: true)
        let failure = "Copy failed. Check the clipboard."
        #expect(try host.staticText(failure).textLayout.fitsWithoutClipping)
        try host.button("Copy Reference").press(requiringCenterHit: true)
        #expect(try host.staticText(failure).textLayout.fitsWithoutClipping)
        let question = try host.byRole(.textField, name: "Question for agent").exactlyOne()
        try question.focus()
        try question.typePrintableASCII("why")
        #expect(reader.window.reading.status.isHidden)
        #expect(reader.window.reading.status.stringValue.isEmpty)
        try reader.recorder.expectMessages([failure], in: host)
    }

    @Test
    func hostedKeptSelectionWrap() throws {
        let reader = KeptTextFixture("314159", title: "Kept Selection")
        defer { reader.close() }
        let panel = try PreparedWindow(reader.window)
        defer { panel.host.close() }
        let board = reader.board
        try #require(board.setString("sentinel", forType: .string))
        let before = HostedPasteboardState(board)
        let wrap = panel.host.byRole(.checkBox, name: "Wrap lines")
        let text = try panel.host.textArea("Kept selection")
        try #require(try wrap.read().checkState == .on)
        try wrap.exactlyOne().press(requiringCenterHit: true)
        try #require(try wrap.read().checkState == .off)
        try reader.verifyWrap(in: panel, expecting: .on)
        #expect(try text.isFocused)
        #expect(try panel.host.textArea("Kept selection").atLookup.value == "314159")
        #expect(HostedPasteboardState(board) == before)
    }

    @Test
    func hostedKeptSearchAndCopy() throws {
        let value = "review 🐇 target 314159"
        let reader = KeptTextFixture(value)
        defer { reader.close() }
        let host = try AppKitHost(window: reader.window)
        defer { host.close() }
        let text = try host.textArea("Kept visible text")
        let before = HostedPasteboardState(reader.board)
        try findKeptMatch(reader, in: host, text: text)
        #expect(HostedPasteboardState(reader.board) == before)
        reader.window.reading.textView.copy(nil)
        #expect(reader.board.string(forType: .string) == "314159")
        reader.find(.showFindPanel)
        let search = try host.searchField("Find in kept text")
        try search.typePrintableASCII("absent")
        #expect(try host.searchField("Find in kept text").atLookup.value == "absent")
        try host.button("Previous").press(requiringCenterHit: true)
        _ = try host.staticText("No matches")
        try host.pressKey(.escape)
        #expect(try text.isFocused)
        #expect(try host.textArea("Kept visible text").atLookup.value == value)
    }

    private func findKeptMatch(_ reader: KeptTextFixture, in host: AppKitHost, text: Element) throws
    {
        reader.find(.showFindPanel)
        let search = try host.searchField("Find in kept text")
        let editor = try #require(reader.window.reading.searchField.currentEditor() as? NSTextView)
        try #require(try search.isFocused)
        #expect(editor.enabledTextCheckingTypes == 0 && !editor.usesFindPanel)
        #expect(reader.window.reading.searchField.recentsAutosaveName == nil)
        try search.typePrintableASCII("314159")
        try host.pressKey(.return)
        try #require(try text.isFocused)
        let match = try text.textSelection
        let expected = NSRange(location: "review 🐇 target ".utf16.count, length: 6)
        #expect(reader.selection == expected)
        #expect(match.range == expected)
        #expect(match.text == "314159")
        reader.find(.showFindPanel)
        try #require(try search.isFocused)
        try host.pressKey(.escape)
        #expect(try text.isFocused)
        #expect(reader.log.events.map(\.action) == [.readerFind])
    }

    @Test
    func hostedFindFeedbackInNarrowSplit() async throws {
        let fixture = try HostedTerminal()
        defer { fixture.close() }
        let right = try await fixture.split()
        try fixture.host.resize(to: NSSize(width: 260, height: 450))
        let field = try fixture.openFind()
        try field.typePrintableASCII("z")
        #expect(try fixture.left.element.geometry.frame.maxX < field.geometry.frame.minX)
        _ = try fixture.host.staticText("No matches")
        try fixture.switchToLeft()
        try await fixture.submit("audit-focus", to: fixture.left, expecting: ["audit-focus"])
        fixture.expectReplies([], in: right)
        #expect(try fixture.host.searchField("Find in Terminal").atLookup.value == "z")
    }
}
