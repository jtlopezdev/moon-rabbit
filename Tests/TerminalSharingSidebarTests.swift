// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func sharingLiveShellKeepsNewOutputAndLaterSelectionsPrivate() async throws {
        let (fixture, session) = try await SelectionFixture().select()
        let window = try #require(session.view.window as? TerminalWindow)
        let frame = window.frame
        let board = fixture.board.changeCount
        let reader = try fixture.open("Ask About Selection…")
        try #require(reader.hostWindow === window && reader.textView.window === window)
        #expect(window.workspaceFrame == frame)
        let draft = try #require(reader.sharing)
        let editor = try draft.editQuestion("Why?")
        let prompt = draft.prompt
        try #require(fixture.app.delegate.focusedReader === reader)
        try fixture.app.type(.escape, in: editor)
        try #require(window.firstResponder === session.view)
        try await useLiveShell(fixture, session: session)
        #expect(fixture.board.changeCount == board)
        #expect(reader.textView.string == "Café 🐇\nretry later")
        try reader.click("Copy for Agent", checkingHost: true)
        #expect(fixture.board.string(forType: .string) == prompt)
        #expect(!prompt.contains("private"))
        #expect(draft.question.stringValue == "Why?")
    }

    private func useLiveShell(_ fixture: SelectionFixture, session: PrismSession) async throws {
        let view = session.terminal
        let window = try #require(view.window)
        let shortcut = try fixture.app.keyEvent(
            "\r", keyCode: UInt16(kVK_Return), in: window, modifiers: .command)
        #expect(!window.performKeyEquivalent(with: shortcut))
        #expect(session.process.sendCount == 0)
        try fixture.app.type("g", keyCode: UInt16(kVK_ANSI_G), in: view)
        try fixture.app.type(.o, in: view)
        try #require(session.send([10]))
        try await waitFor("fresh output in the original pane") { view.string.hasPrefix("done") }
        try #require(session.send(Array("private-after-sharing\n".utf8)))
        try await expectOutput("private-after-sharing", in: view.string)
        view.selectOccurrence("private-after-sharing")
        #expect(fixture.app.delegate.readers.drafts.count == 1)
    }

    @Test
    func sharingSwitchAndClosePreserveTheShellAndOtherDraft() async throws {
        let (fixture, session) = try await SelectionFixture().select()
        let window = try #require(session.view.window as? TerminalWindow)
        let frame = window.frame
        let first = try fixture.shareAndResume()
        session.terminal.setSelectedRange(NSRange(location: 0, length: 7))
        let second = try fixture.shareAndResume()
        try #require(second.textView.string == "private")
        try #require(first.textView.window == nil)
        let choices = try #require(second.sharing?.choices)
        try #require(!choices.isHidden && choices.numberOfItems == 2)
        choices.selectItem(at: 0)
        try #require(choices.sendAction(choices.action, to: choices.target))
        try #require(window.sharingSidebar?.current === first)
        #expect(first.textView.string == "Café 🐇\nretry later")
        try fixture.app.press(.close, in: window)
        #expect(window.sharingSidebar?.current === second)
        try second.click("Close Shared Selection", checkingHost: true)
        #expect(fixture.app.delegate.readers.drafts.isEmpty && window.sharingSidebar == nil)
        #expect(window.firstResponder === session.view && window.frame == frame)
        #expect(session.isRunning && session.process.sendCount == 0)
    }

    @Test
    func sharingFindAndPreviewStayInTheInspectorAtMinimumSize() async throws {
        let (fixture, session) = try await SelectionFixture().select()
        let reader = try fixture.open("Ask About Selection…")
        let window = try #require(reader.hostWindow)
        window.setContentSize(window.contentMinSize)
        let frame = window.frame
        try reader.click("Exact prompt", checkingHost: true)
        try fixture.app.press(.find, in: window)
        let search = try #require(reader.searchField.currentEditor() as? NSTextView)
        search.insertText("retry", replacementRange: search.selectedRange())
        try fixture.app.type(.enter, in: search)
        try #require(window.firstResponder === reader.textView)
        #expect(reader.textView.selectedRange() == NSRange(location: 8, length: 5))
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(reader.textView.visibleRect.height >= 48)
        #expect(try #require(reader.sharing).disclosure.scroll.visibleRect.height >= 72)
        #expect(window.frame == frame)
        try reader.click("Close Shared Selection", checkingHost: true)
        #expect(window.firstResponder === session.view)
        #expect(window.frame == frame && session.process.sendCount == 0)
    }
}

extension TerminalWindowTests {
    @Test
    func sharingFocusShortcutReusesTheDraftWithoutResampling() async throws {
        let (fixture, session) = try await SelectionFixture().select()
        let key = try #require(session.view.window)
        let item = try #require(fixture.edit.item(withTitle: "Switch Between Terminal and Agent"))
        #expect(!fixture.app.delegate.validateMenuItem(item))
        let reader = try fixture.shareAndResume()
        let original = reader.textView.string
        let before = fixture.board.changeCount
        session.terminal.setSelectedRange(NSRange(location: 0, length: 7))
        let modifiers: NSEvent.ModifierFlags = [.option, .command]
        try fixture.app.press("a", keyCode: UInt16(kVK_ANSI_A), in: key, modifiers: modifiers)
        let field = try #require(reader.sharing?.question.currentEditor())
        #expect(field === key.firstResponder)
        try fixture.app.press("a", keyCode: UInt16(kVK_ANSI_A), in: key, modifiers: modifiers)
        #expect(key.firstResponder === session.view)
        #expect(reader.textView.string == original)
        #expect(fixture.app.delegate.readers.drafts.count == 1)
        #expect(session.process.sendCount == 0 && fixture.board.changeCount == before)
    }

    @Test
    func sharingClosingTheSourceDetachesTheExactDraftAndPreview() async throws {
        let (fixture, session) = try await SelectionFixture().select()
        let first = try fixture.shareAndResume()
        let (reader, draft) = try fixture.openQuestion()
        try draft.editQuestion("Why?")
        try reader.click("Exact prompt", checkingHost: true)
        let before = draft.prompt
        session.view.window?.close()
        let detached = try #require(reader.hostWindow as? TerminalReadingWindow)
        #expect(session.isClosed && first.hostWindow?.isVisible == true && detached.isVisible)
        #expect(!detached.isRestorable && detached.reading === reader && reader.sidebar == nil)
        #expect(draft.choices.isHidden && !draft.disclosure.scroll.isHidden)
        try reader.click("Copy for Agent", checkingHost: true)
        #expect(fixture.board.string(forType: .string) == before)
        try reader.click("Exact prompt", checkingHost: true)
        #expect(draft.disclosure.scroll.isHidden && !reader.status.isHidden)
        #expect(reader.status.stringValue == "Prompt copied")
        #expect(draft.question.stringValue == "Why?")
        #expect(first.textView.string == reader.textView.string)
    }
}

extension TerminalWindowTests {
    @Test
    func sharingPreservesAnUnsubmittedInteractiveZshCommand() async throws {
        let (fixture, session) = try await SelectionFixture(plan: liveZshPlan).select("live> ")
        let view = session.terminal
        try #require(session.send(Array("printf '%s%s' private-".utf8)))
        try await expectOutput("private-", in: view.string)
        view.selectOccurrence("public excerpt")
        let (reader, draft) = try fixture.openQuestion()
        let editor = try draft.editQuestion("Why?")
        try fixture.app.type(.escape, in: editor)
        try #require(view.window?.firstResponder === view)
        try #require(session.send(Array("continued\r".utf8)))
        try await expectOutput("private-continued", in: view.string)
        try reader.click("Copy for Agent", checkingHost: true)
        let expected = SharedExcerpt(id: draft.excerpt.id, text: "public excerpt").prompt(
            question: "Why?")
        #expect(fixture.board.string(forType: .string) == expected)
    }
}

extension TerminalWindowTests {
    @Test
    func sharingTitlebarAskOnlyAppearsForTheFocusedSelection() async throws {
        let (fixture, session) = try await SelectionFixture().select()
        let window = try #require(session.view.window as? TerminalWindow)
        let ask = try #require(window.titlebar.ask)
        try #require(!ask.isHidden && ask.accessibilityLabel() == "Ask About Selection")
        let original = session.terminal.selectedRanges
        let before = fixture.board.changeCount
        session.terminal.setSelectedRange(NSRange(location: 0, length: 0))
        #expect(ask.isHidden && !ask.accessibilityPerformPress())
        session.terminal.selectedRanges = original
        try #require(window.makeFirstResponder(nil))
        #expect(ask.isHidden && fixture.app.delegate.readers.drafts.isEmpty)
        try #require(window.makeFirstResponder(session.view))
        try pressTitlebarAsk(ask, in: window)
        try #require(ask.isHidden)
        let reader = try #require(window.sharingSidebar?.current)
        #expect(reader.textView.string == "Café 🐇\nretry later")
        #expect(reader.sharing?.question.currentEditor() === window.firstResponder)
        #expect(fixture.board.changeCount == before && session.process.sendCount == 0)
    }

    private func pressTitlebarAsk(_ button: NSButton, in window: TerminalWindow) throws {
        window.contentView?.superview?.layoutSubtreeIfNeeded()
        let titlebar = window.titlebar
        let point = NSPoint(x: button.frame.midX, y: button.frame.midY)
        try #require(titlebar.hitTest(titlebar.convert(point, to: titlebar.superview)) === button)
        try #require(button.accessibilityPerformPress())
    }
}

private let liveZshPlan = shellFixture(
    #"""
    printf 'public excerpt\n'
    exec /usr/bin/env -i PATH=/usr/bin:/bin TERM=xterm-256color PS1='live> ' /bin/zsh -dfi
    """#)
