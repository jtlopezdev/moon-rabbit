// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func citationFromAnotherWindowReturnsToItsOwnPaneAfterSourceClose(inspect: Bool) async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let source = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        let delegate = fixture.app.delegate
        delegate.newWindow(nil)
        let controller = try #require(delegate.controllers.last)
        let agent = try #require(controller.focusedCommandSession as? PrismSession)
        let window = try #require(controller.terminalWindow)
        delegate.windowSelection = {
            TerminalWindowSelection(key: window, main: window, ordered: [window])
        }
        source.view.window?.close()
        try #require(reader.hostWindow is TerminalReadingWindow)
        try await selectReference(id, in: agent)
        try #require(window.titlebar.ask?.accessibilityPerformPress() == true)
        try #require(reader.textView.accessibilitySelectedText() == "retry later")
        try #require(window.makeFirstResponder(nil))
        let focused =
            try inspect ? inspectDetachedPrompt(in: reader, app: fixture.app) : reader.textView
        try fixture.app.type("\u{1b}", keyCode: 53, in: focused)
        #expect(window.firstResponder === agent.terminal && agent.process.sendCount == 1)
        #expect(reader.textView.returnFromCitation == nil)
    }

    private func selectReference(_ id: String, in agent: PrismSession) async throws {
        try await waitFor("the other window") { agent.terminal.string.contains("Café") }
        try #require(agent.send(Array("go\n\(id):2\n".utf8)))
        try await waitFor("the cross-window reference") { agent.terminal.string.contains(id) }
        agent.terminal.setSelectedRange((agent.terminal.string as NSString).range(of: id + ":2"))
    }

    private func inspectDetachedPrompt(in reader: TerminalReading, app: AppFixture)
        throws -> NSTextView
    {
        let draft = try #require(reader.sharing)
        let host = try #require(reader.hostWindow)
        let button = try #require(alertButton("Exact prompt", in: reader.view))
        try app.type("\t", keyCode: 48, in: reader.textView)
        let copy = try #require(alertButton("Copy for Agent", in: reader.view))
        try app.type("\t", keyCode: 48, in: copy)
        try #require(host.firstResponder === button)
        try #require(button.accessibilityPerformPress())
        let text = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        try #require(text.string == draft.prompt && host.makeFirstResponder(text))
        text.selectAll(nil)
        try #require(text.accessibilitySelectedText() == draft.prompt)
        return text
    }

    @Test
    func citationOffersOneContextualActionAndPreservesNativeCopy() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        let view = session.terminal
        let button = try #require((view.window as? TerminalWindow)?.titlebar.ask)
        try #require(session.send(Array("go\n\(id) \(id):2 \(id):1-2 \(id):3\n".utf8)))
        try await waitFor("three addresses") { view.string.contains("\(id):3") }
        view.setSelectedRange((view.string as NSString).range(of: id + ":3"))
        #expect(button.title == "Ask")
        let range = (view.string as NSString).range(of: id + ":2")
        view.setSelectedRange(range, affinity: .downstream, stillSelecting: true)
        #expect(button.title == "Ask")
        view.setSelectedRange(range, affinity: .downstream, stillSelecting: false)
        #expect(button.title == "Show line 2")
        view.copy(nil)
        #expect(fixture.board.string(forType: .string) == id + ":2")
        try checkCitationActions(in: fixture, reader: reader, session: session, button: button)
    }

    private func checkCitationActions(
        in fixture: SelectionFixture, reader: TerminalReading, session: PrismSession,
        button: NSButton
    ) throws {
        let before = fixture.board.changeCount
        let id = try #require(reader.sharing?.excerpt.id)
        let view = session.terminal
        let window = try #require(view.window as? TerminalWindow)
        let titles = [(":2", "line 2"), (":1-2", "lines 1–2"), ("", "excerpt")]
        for (suffix, label) in titles {
            view.setSelectedRange((view.string as NSString).range(of: id + suffix))
            try #require(button.accessibilityLabel() == "Show \(label)")
            window.titlebar.layoutSubtreeIfNeeded()
            #expect(button.frame.width >= button.intrinsicContentSize.width)
            try #require(button.accessibilityPerformPress())
            #expect(reader.status.stringValue == "Showing \(label)")
            #expect(reader.sharing?.reference.title == id + suffix)
            #expect(
                reader.textView.selectedRange() == reader.sharing?.excerpt.range(for: id + suffix))
            #expect(window.firstResponder === reader.textView)
            try fixture.app.type("\u{1b}", keyCode: 53, in: reader.textView)
            #expect(window.firstResponder === view)
        }
        #expect(fixture.board.changeCount == before && session.process.sendCount == 1)
        #expect(fixture.app.delegate.readers.drafts == [reader])
        #expect(try fixture.open("Ask About Selection…").textView.string == id)
    }

    @Test
    func citationClosedBetweenSelectionAndClickCannotBecomeAsk() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let other = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        let before = fixture.board.changeCount
        let view = session.terminal
        let window = try #require(view.window as? TerminalWindow)
        let button = try #require(window.titlebar.ask)
        try #require(session.send(Array("go\n\(id):2\n".utf8)))
        try await waitFor("reference to the first reading") { view.string.contains(id) }
        view.setSelectedRange((view.string as NSString).range(of: id + ":2"))
        try #require(button.title == "Show line 2")
        let offer = try #require(TerminalCitation(in: fixture.app.delegate, view: view))
        reader.close()
        try #require(!button.accessibilityPerformPress())
        #expect(!offer.follow(in: fixture.app.delegate))
        #expect(fixture.app.delegate.readers.drafts == [other])
        #expect(!other.hasTextSelection && window.firstResponder === view)
        #expect(fixture.board.changeCount == before && session.process.sendCount == 1)
    }

    @Test
    func citationIsBoundToTheOriginalTokenAndDisplay() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        let view = session.terminal
        try #require(session.send(Array("go\n\(id):2\n".utf8)))
        try await waitFor("the second line citation") { view.string.contains(id) }
        let range = (view.string as NSString).range(of: id + ":2")
        view.setSelectedRange(range)
        let offer = try #require(TerminalCitation(in: fixture.app.delegate, view: view))
        view.setSelectedRange((view.string as NSString).range(of: id))
        #expect(!offer.follow(in: fixture.app.delegate))
        view.setSelectedRange(range)
        let size = view.frame.size
        view.setFrameSize(NSSize(width: size.width + 80, height: size.height))
        view.setFrameSize(size)
        view.setSelectedRange(range)
        #expect(!offer.follow(in: fixture.app.delegate))
        #expect(!reader.hasTextSelection && view.window?.firstResponder === view)
    }

    @Test
    func citationDuringAnIdenticalPendingRedrawNeverCreatesADraft() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        let view = session.terminal
        try #require(session.send(Array("go\n\(id):2\n".utf8)))
        try await waitFor("a citation to select") { view.string.contains(id) }
        let button = try #require((view.window as? TerminalWindow)?.titlebar.ask)
        let range = (view.string as NSString).range(of: id + ":2")
        session.dataReceived(slice: Array("\r\(id):2".utf8)[...])
        try #require(session.liveRevision != view.displayedRevision)
        view.setSelectedRange(range)
        try #require(button.title == "Show line 2")
        try #require(!button.accessibilityPerformPress())
        #expect(!reader.hasTextSelection && view.window?.firstResponder === view)
        try await waitFor("the identical redraw") { session.liveRevision == view.displayedRevision }
        #expect(fixture.app.delegate.readers.drafts == [reader])
        #expect(!reader.hasTextSelection && session.process.sendCount == 1)
    }
}

extension TerminalWindowTests {
    @Test
    func citationToEmptyLineIsAnnouncedAndCopiedUntilSelectionChanges() throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let id = "MR7A31BFC0"
        let draft = TerminalSelectionSharing(
            excerpt: SharedExcerpt(id: id, text: "\ncache miss  \nretry later\n"),
            showSource: { false },
            copy: { fixture.board.setString($0, forType: .string) })
        var spoken: [String] = []
        let reader = TerminalReading(
            .shared(draft), log: fixture.activity.runtime, pasteboard: fixture.board,
            announce: { _, message in spoken.append(message) })
        fixture.app.delegate.readers.present(reader, beside: nil)
        let address = try #require(draft.excerpt.resolve(id + ":4"))
        try #require(reader.revealCitation(address))
        #expect(reader.textView.selectedRange() == NSRange(location: 26, length: 0))
        #expect(spoken == ["Showing line 4"])
        reader.textView.setSelectedRange(address.range)
        draft.reference.performClick(nil)
        #expect(fixture.board.string(forType: .string) == id + ":4")
        reader.textView.setSelectedRange(NSRange(location: 1, length: 3))
        #expect(draft.reference.title == id + ":2")
        reader.textView.setSelectedRange(address.range)
        #expect(draft.reference.title == id)
    }

    @Test
    func citationChecksOnlyOneShortSelectionIncludingSoftWraps() {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let view = session.terminal
        view.recordCopy(with: fixture.activity)
        let id = "MR7A31BFC0"
        view.show(
            [[PrismViewCell(text: id)], [PrismViewCell(text: ":2")]], cursor: nil,
            joins: [false, true])
        view.selectAll(nil)
        #expect(session.selectedReference() == id + ":2")
        view.selectedRanges = [
            NSValue(range: NSRange(location: 0, length: 10)),
            NSValue(range: NSRange(location: 11, length: 2)),
        ]
        #expect(session.selectedReference() == nil)
        for input in [String(repeating: "a", count: 129), String(repeating: "🐇", count: 33)] {
            view.show([[PrismViewCell(text: input)]], cursor: nil)
            view.selectAll(nil)
            #expect(session.selectedReference() == nil)
        }
    }
}
