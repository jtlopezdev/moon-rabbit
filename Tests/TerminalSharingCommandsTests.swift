// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func sharingKeyboardShortcutsKeepTheQuestionOutOfTheShell() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let window = try #require(session.view.window)
        let before = session.process.sendCount
        try fixture.app.press(
            "A", keyCode: UInt16(kVK_ANSI_A), in: window, modifiers: [.command, .shift])
        let reader = try #require(fixture.app.delegate.readers.drafts.first)
        let sharing = try #require(reader.sharing)
        let editor = try #require(sharing.question.currentEditor() as? NSTextView)
        editor.insertText("Why?", replacementRange: editor.selectedRange())
        try copyUsingShortcut(in: window, app: fixture.app)
        #expect(fixture.board.string(forType: .string) == sharing.excerpt.prompt(question: "Why?"))
        #expect(session.process.sendCount == before)
        try fixture.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: editor)
        let citation = "\(sharing.excerpt.id):1-2"
        try #require(session.send(Array("go\n\(citation)\n".utf8)))
        try await waitFor("a citation") { session.terminal.string.contains(citation) }
        session.terminal.setSelectedRange((session.terminal.string as NSString).range(of: citation))
        try fixture.app.press(
            "R", keyCode: UInt16(kVK_ANSI_R), in: window, modifiers: [.command, .shift])
        #expect(reader.textView.selectedRange().length == sharing.excerpt.text.utf16.count)
        #expect(reader.hostWindow?.firstResponder === reader.textView)
        #expect(session.process.sendCount == before + 1)
    }

    private func copyUsingShortcut(in window: NSWindow, app: AppFixture) throws {
        let copy = try app.keyEvent(
            "\r", keyCode: UInt16(kVK_Return), in: window, modifiers: .command)
        try #require(window.performKeyEquivalent(with: copy))
    }

    @Test
    func sharingCommandClickFollowsOnlyAnOpenReference() async throws {
        let plan = shellFixture(
            #"""
            /bin/stty raw -echo || exit 1
            printf 'first\r\nsecond'
            IFS= read -r word && printf '\033[2J\033[H(%s). ' "$word"
            IFS= read -r finish
            """#)
        let fixture = SelectionFixture(plan: plan)
        defer { fixture.close() }
        let session = try await fixture.ready("first\nsecond")
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        try #require(session.send(Array("\(id):2\n".utf8)))
        let view = session.terminal
        try await waitFor("the reference in a sentence") { view.string.hasPrefix("(\(id):2).") }
        let before = session.process.sendCount
        try inspectSentence(in: view, reader: reader, id: id, fixture: fixture)
        try commandClickReference(in: view)
        #expect(reader.textView.selectedRange() == NSRange(location: 6, length: 6))
        #expect(reader.status.stringValue == "Showing line 2")
        reader.close()
        #expect(!session.links.follow(at: 3))
        #expect(!session.links.follow(at: -1))
        #expect(session.process.sendCount == before)
    }

    private func inspectSentence(
        in view: PrismTerminalView, reader: TerminalReading, id: String, fixture: SelectionFixture
    ) throws {
        let window = try #require(view.window as? TerminalWindow)
        let sentence = "(\(id):2)."
        let selected = (view.string as NSString).range(of: sentence)
        view.setSelectedRange(selected)
        let button = try #require(window.titlebar.ask)
        try #require(button.title == "Show line 2" && button.toolTip?.contains("⌘-click") == true)
        view.copy(nil)
        try #require(fixture.board.string(forType: .string) == sentence)
        try #require(button.accessibilityPerformPress())
        try #require(reader.textView.accessibilitySelectedText() == "second")
        try fixture.app.type("\u{1b}", keyCode: 53, in: reader.textView)
        try #require(view.selectedRange() == selected && window.firstResponder === view)
        view.setSelectedRange((view.string as NSString).range(of: id))
        #expect(button.title == "Show excerpt")
        view.setSelectedRange(NSRange(location: 0, length: 0))
    }

    private func commandClickReference(in view: PrismTerminalView) throws {
        let window = try #require(view.window)
        let click = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: view.convert(NSPoint(x: 25, y: 8), to: nil),
                modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
        view.mouseDown(with: click)
    }

    @Test
    func sharingFindAcceptsAnExternalCitationAndLiteralText() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        session.view.window?.close()
        let find = try #require(fixture.edit.item(withTitle: "Find")?.submenu)
        let next = try #require(find.item(withTitle: "Find Next"))
        let window = try #require(reader.hostWindow as? TerminalReadingWindow)
        fixture.app.delegate.windowSelection = {
            TerminalWindowSelection(key: window, main: window, ordered: [window])
        }
        reader.searchField.stringValue = " \(id):1 "
        find.performActionForItem(at: find.index(of: next))
        #expect(reader.status.stringValue == "Showing line 1")
        #expect(
            reader.textView.selectedRange()
                == (reader.textView.string as NSString).range(of: "Café 🐇"))
        reader.searchField.stringValue = "later"
        find.performActionForItem(at: find.index(of: next))
        #expect(reader.status.isHidden)
        #expect(
            reader.textView.selectedRange()
                == (reader.textView.string as NSString).range(of: "later"))
    }

    @Test
    func sharingFocusAndCopyUseOnlyTheSelectedText() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let sends = session.process.sendCount
        let before = fixture.board.changeCount
        let reader = try fixture.open("Ask About Selection…")
        let sharing = try #require(reader.sharing)
        let editor = try #require(sharing.question.currentEditor() as? NSTextView)
        #expect(reader.hostWindow?.firstResponder === editor)
        #expect(reader.textView.string == "Café 🐇\nretry later")
        #expect(sharing.label == "2 selected lines")
        #expect(fixture.app.delegate.readers.windows.isEmpty && !reader.textView.isEditable)
        editor.insertText("Why?", replacementRange: editor.selectedRange())
        try #require(fixture.board.changeCount == before)
        try pressSharingButton("Copy for Agent", in: reader)
        let prompt = try #require(fixture.board.string(forType: .string))
        #expect(prompt == sharing.excerpt.prompt(question: "Why?"))
        #expect(!prompt.contains("private"))
        #expect(reader.status.stringValue == "Prompt copied")
        try expectFeedbackContrast(reader.status)
        #expect(session.process.sendCount == sends)
        #expect(fixture.activity.runtime.events.isEmpty)
    }

    @Test
    func sharingRestoresTheSourceOnlyWhileCurrent() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        // Capture this test's selection after any sidebar-induced reflow.
        _ = try fixture.shareAndResume()
        _ = try await fixture.ready()
        let original = session.terminal.selectedRange()
        let reader = try fixture.shareAndResume()
        #expect(reader.hostWindow?.firstResponder === session.view)
        session.terminal.setSelectedRange(NSRange(location: 0, length: 3))
        try pressSharingButton("Show in Terminal", in: reader)
        #expect(session.terminal.selectedRange() == original)
        #expect(session.terminal.window?.firstResponder === session.terminal)
        #expect(reader.status.isHidden)
        try #require(session.send(Array("go\n".utf8)))
        try await waitFor("the second screen") { session.terminal.string.hasPrefix("done") }
        let replacement = NSRange(location: 0, length: 4)
        session.terminal.setSelectedRange(replacement)
        try pressSharingButton("Show in Terminal", in: reader)
        #expect(session.terminal.selectedRange() == replacement)
        session.view.window?.close()
        try pressSharingButton("Show in Terminal", in: reader)
        #expect(reader.status.stringValue.contains("Original unavailable"))
        #expect(reader.textView.string == "Café 🐇\nretry later")
    }

    @Test
    func sharingResolvesOneFrozenExcerptAndRetiresItOnClose() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let window = try #require(session.view.window)
        let first = try fixture.shareAndResume()
        let second = try fixture.shareAndResume()
        let id = try #require(first.sharing?.excerpt.id)
        #expect(second.sharing?.excerpt.id != id)
        let citation = "\(id):2"
        try #require(session.send(Array("go\n\(citation)\n".utf8)))
        try await waitFor("the reply to arrive") { session.terminal.string.contains(citation) }
        session.terminal.setSelectedRange((session.terminal.string as NSString).range(of: citation))
        try fixture.perform("Reveal Evidence")
        #expect(
            first.textView.selectedRange()
                == (first.textView.string as NSString).range(of: "retry later"))
        #expect(first.hostWindow?.firstResponder === first.textView)
        #expect(first.status.stringValue == "Showing line 2")
        #expect(!second.hasTextSelection)
        first.close()
        try fixture.perform("Reveal Evidence")
        try await dismissReadingWarning(window, message: "Couldn’t Reveal Evidence")
        #expect(!second.hasTextSelection)
    }
}

extension TerminalWindowTests {
    @Test
    func sharingValidationAndDispatchRequireTheFocusedSelection() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let window = try #require(session.view.window)
        let item = try #require(fixture.edit.item(withTitle: "Share Selection…"))
        fixture.edit.update()
        try #require(item.isEnabled)
        try #require(window.makeFirstResponder(nil))
        fixture.app.delegate.shareSelection(item)
        #expect(fixture.app.delegate.readers.drafts.isEmpty)
        try #require(window.makeFirstResponder(session.terminal))
        session.terminal.setSelectedRange(NSRange(location: 0, length: 0))
        fixture.edit.update()
        #expect(!item.isEnabled)
        fixture.app.delegate.shareSelection(item)
        try await dismissReadingWarning(window, message: "Couldn’t Share Selection")
        #expect(fixture.app.delegate.readers.drafts.isEmpty)
        session.terminal.setSelectedRange(NSRange(location: 0, length: 7))
        let reader = try fixture.shareAndResume()
        #expect(reader.sharing?.label == "1 selected line")
        #expect(reader.textView.string == "private")
    }

    private func pressSharingButton(_ title: String, in reader: TerminalReading) throws {
        let content = reader.view
        let button = try #require(alertButton(title, in: content))
        button.performClick(nil)
    }
}
