// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

extension TerminalHostedAccessibilityTests {
    @Test
    func hostedPromptPreviewTracksOnlyTheDraft() throws {
        let fixture = KeptTextFixture("first\nCafé 🐇", visible: false, title: "Shared Selection")
        defer { fixture.close() }
        let reader = fixture.window
        let draft = shareForPreview(fixture)
        let host = try AppKitHost(window: reader)
        defer { host.close() }
        let before = fixture.board.changeCount
        let initial = reader.frame.size
        let disclosure = try host.button("Agent interface")
        try #require(draft.disclosure.scroll.isHidden)
        try disclosure.press(requiringCenterHit: true)
        let prompt = try host.textArea("Exact prompt for agent")
        #expect(prompt.atLookup.value == draft.prompt)
        #expect(reader.frame.height > initial.height)
        try editQuestion(in: host, draft: draft)
        #expect(fixture.board.changeCount == before)
        try host.button("Copy for Agent").press(requiringCenterHit: true)
        #expect(fixture.board.string(forType: .string) == draft.prompt)
        #expect(try host.staticText("Copied").textLayout.fitsWithoutClipping)
        try host.button("Agent interface").press(requiringCenterHit: true)
        #expect(draft.disclosure.scroll.isHidden)
        #expect(reader.frame.size == initial)
        #expect(reader.textView.string == draft.excerpt.text)
    }

    private func shareForPreview(_ fixture: KeptTextFixture) -> TerminalSelectionSharing {
        let excerpt = SharedExcerpt(id: "MR12345678", text: fixture.window.textView.string)
        let draft = TerminalSelectionSharing(
            excerpt: excerpt, showSource: { false },
            copy: { [board = fixture.board] text in
                board.clearContents()
                return board.setString(text, forType: .string)
            })
        fixture.window.installSharing(draft)
        return draft
    }

    private func editQuestion(in host: AppKitHost, draft: TerminalSelectionSharing) throws {
        let field = try host.byRole(.textField, name: "Question for agent").exactlyOne()
        try field.focus(requiringCenterHit: true)
        try host.typePrintableASCII("Why?")
        #expect(try host.textArea("Exact prompt for agent").atLookup.value == draft.prompt)
        try host.pressKey(.delete)
        #expect(try host.textArea("Exact prompt for agent").atLookup.value == draft.prompt)
        try host.pressKey(.escape)
        #expect(try host.textArea("Shared selection").isFocused)
    }

    @Test
    func hostedCopyReferenceFollowsTheSelectedLines() throws {
        let fixture = KeptTextFixture(
            "first\nCafé 🐇\nlast", visible: false, title: "Shared Selection")
        defer { fixture.close() }
        let draft = shareForPreview(fixture)
        let host = try AppKitHost(window: fixture.window)
        defer { host.close() }
        try host.resize(to: fixture.window.contentMinSize)
        let original = draft.prompt
        try host.button("Copy Reference").press(requiringCenterHit: true)
        #expect(fixture.board.string(forType: .string) == draft.excerpt.id)
        let before = fixture.board.changeCount
        fixture.window.textView.setSelectedRange(NSRange(location: 6, length: 10))
        #expect(draft.reference.title == "MR12345678:2-3")
        #expect(fixture.board.changeCount == before)
        try host.button("Copy Reference").press(requiringCenterHit: true)
        #expect(fixture.board.string(forType: .string) == "MR12345678:2-3")
        #expect(try host.staticText("Reference copied").textLayout.fitsWithoutClipping)
        #expect(draft.prompt == original)
        #expect(draft.stage.stringValue == "Preview")
    }

    @Test
    func hostedLongQuestionStaysIntactInThePreviewAndClipboard() throws {
        let fixture = KeptTextFixture("🐇", visible: false, title: "Shared Selection")
        defer { fixture.close() }
        let draft = shareForPreview(fixture)
        let host = try AppKitHost(window: fixture.window)
        defer { host.close() }
        try host.resize(to: fixture.window.contentMinSize)
        try host.button("Agent interface").press(requiringCenterHit: true)
        let field = try host.byRole(.textField, name: "Question for agent").exactlyOne()
        try field.focus(requiringCenterHit: true)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        let question = String(repeating: "How does this affect Café 🐇? ", count: 20)
        editor.insertText(question, replacementRange: editor.selectedRange())
        #expect(try host.textArea("Exact prompt for agent").atLookup.value == draft.prompt)
        #expect(draft.prompt.hasPrefix(question + "\n\n"))
        try host.pressKey(.escape)
        let copy = try host.button("Copy for Agent")
        #expect(try !copy.overlaps(field))
        try copy.press(requiringCenterHit: true)
        #expect(fixture.board.string(forType: .string) == draft.prompt)
    }

    @Test
    func hostedSharedFindUsesTheSourceWithoutChangingThePrompt() throws {
        let fixture = KeptTextFixture(
            "first\nsecond\nfirst", visible: false, title: "Shared Selection")
        defer { fixture.close() }
        let reader = fixture.window
        let draft = shareForPreview(fixture)
        let host = try AppKitHost(window: reader)
        defer { host.close() }
        try host.resize(to: reader.contentMinSize)
        try host.button("Find text or a reference").press(requiringCenterHit: true)
        let field = try host.searchField("Find text or a reference")
        #expect(try field.isFocused)
        try host.typePrintableASCII("second")
        try host.button("Next").press(requiringCenterHit: true)
        let document = try host.textArea("Shared selection")
        #expect(try document.textSelection.text == "second")
        try host.button("Find text or a reference").press(requiringCenterHit: true)
        #expect(draft.search.isHidden)
        fixture.find(.showFindPanel)
        try host.pressKey(.escape)
        #expect(draft.search.isHidden)
        #expect(try document.isFocused)
        #expect(draft.question.stringValue.isEmpty)
    }
}
