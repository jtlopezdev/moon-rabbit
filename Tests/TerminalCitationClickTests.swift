// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [true, false])
    func commandClickRestoresThePaneThatWasTyping(fromShell: Bool) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.pair()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        try split.control("Show Terminal").performClick(nil)
        try await split.recipient.presentUpdate("\u{1b}[2J\u{1b}[H[\(id):1–2] Missing fact?")
        let origin = fromShell ? split.human.terminal : split.recipient.terminal
        try #require(split.window.makeFirstResponder(origin))
        split.recipient.dataReceived(slice: Array("\r\nWorking 2".utf8)[...])
        try #require(split.recipient.liveRevision != split.recipient.terminal.displayedRevision)
        try clickCitation(in: split)
        try #require(split.window.firstResponder === reader.textView)
        try #require(reader.textView.accessibilitySelectedText() == SharingSplit.selected)
        try split.checkUndisclosed()
        try fixture.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: reader.textView)
        try #require(split.window.firstResponder === origin)
        try split.checkUndisclosed()
        try await verifyTyping(in: split, origin: origin)
    }

    enum ReplacedReference: CaseIterable { case changed, shifted, erased }

    @Test(arguments: ReplacedReference.allCases)
    func aPendingFrameCannotRedirectACommandClick(replacement: ReplacedReference) async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        let view = session.terminal
        let before = fixture.board.changeCount
        let next =
            switch replacement {
            case .changed: "[\(id):1]"
            case .shifted: " [\(id):2]"
            case .erased: "Working"
            }
        try await session.presentUpdate("\u{1b}[2J\u{1b}[H[\(id):2] ready")
        session.dataReceived(slice: Array("\r\u{1b}[K\(next)".utf8)[...])
        try #require(session.liveRevision != view.displayedRevision)
        try #require(!session.links.follow(at: 3))
        try #require(!reader.hasTextSelection && view.window?.firstResponder === view)
        try await waitFor("the replacement frame") {
            session.liveRevision == view.displayedRevision
        }
        #expect(!reader.hasTextSelection && session.process.sendCount == 0)
        #expect(
            fixture.board.changeCount == before && fixture.app.delegate.readers.drafts == [reader])
    }

    func clickCitation(in split: SharingSplit, at position: NSPoint = NSPoint(x: 25, y: 8)) throws {
        let pane = split.recipient.terminal
        let host = split.window
        host.contentView?.layoutSubtreeIfNeeded()
        let point = pane.convert(position, to: nil)
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: .command,
                    timestamp: 0, windowNumber: host.windowNumber, context: nil, eventNumber: 0,
                    clickCount: 1, pressure: 0))
        }
        let release = try event(.leftMouseUp)
        split.fixture.app.application.postEvent(release, atStart: true)
        host.sendEvent(try event(.leftMouseDown))
    }

    private func verifyTyping(in split: SharingSplit, origin: PrismTerminalView) async throws {
        try split.fixture.app.type("x", keyCode: UInt16(kVK_ANSI_X), in: origin)
        let left = origin === split.human.terminal
        let command = SharingSplit.command + (left ? "x" : "")
        try await verifyPastedBytes(Data(command.utf8), at: split.input)
        try await verifyPastedBytes(left ? Data() : Data("x".utf8), at: split.bytes)
        #expect(split.fixture.board.changeCount == split.changes)
    }
}

extension TerminalWindowTests {
    @Test(arguments: [true, false], [true, false])
    func anIncompleteRangeKeepsTheTypingPaneUntilExplicitlySelected(enclosed: Bool, tail: Bool)
        async throws
    {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.pair()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        try split.control("Show Terminal").performClick(nil)
        let word = enclosed ? "(\(id):1-\r\n  2)." : "\(id):1-\r\n  2"
        try await split.recipient.presentUpdate("\u{1b}[2J\u{1b}[H\(word)\r\nWaiting")
        let shell = split.human.terminal
        try #require(split.window.makeFirstResponder(shell))
        let rect = try visibleText(tail ? "  2" : id, in: split.recipient.terminal)
        try clickCitation(in: split, at: NSPoint(x: rect.maxX - 6, y: rect.midY))
        try #require(split.window.firstResponder === shell)
        try #require(split.window.sharingSidebar?.panel?.mode == .collapsed)
        try split.checkUndisclosed()
        try await verifyTyping(in: split, origin: shell)
        try followCompleteRange(word, in: split, reader: reader)
        try await verifyPastedBytes(Data(), at: split.bytes)
    }

    private func followCompleteRange(
        _ word: String, in split: SharingSplit, reader: TerminalReading
    ) throws {
        let pane = split.recipient.terminal
        try #require(split.window.makeFirstResponder(pane))
        let literal = word.replacingOccurrences(of: "\r\n", with: "\n")
        let range = (pane.string as NSString).range(of: literal)
        try #require(range.location != NSNotFound)
        pane.setSelectedRange(range)
        try #require(pane.accessibilitySelectedText() == literal)
        try split.fixture.app.pressSelectionButton("Show lines 1–2", in: split.window)
        try #require(split.window.firstResponder === reader.textView)
        #expect(reader.textView.accessibilitySelectedText() == SharingSplit.selected)
        #expect(split.fixture.board.changeCount == split.changes)
    }
}

extension TerminalWindowTests {
    @Test(arguments: [true, false], [true, false])
    func clickingOneMemberOfAPrintedPairChecksBothTargets(first: Bool, valid: Bool) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.pair()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        try split.control("Show Terminal").performClick(nil)
        let left = id + (valid || first ? ":1" : ":0")
        let right = id + (valid || !first ? ":1-2" : ":1-3")
        try await split.recipient.presentUpdate("\u{1b}[2J\u{1b}[H  (\(left), \(right)).")
        let shell = split.human.terminal
        try #require(split.window.makeFirstResponder(shell))
        let point = try visibleText(first ? left : right, in: split.recipient.terminal)
        try clickCitation(in: split, at: NSPoint(x: point.midX, y: point.midY))
        try checkPrintedPair(first: first, valid: valid, in: split, reader: reader)
        try split.checkUndisclosed()
        try await verifyTyping(in: split, origin: shell)
    }

    private func checkPrintedPair(
        first: Bool, valid: Bool, in split: SharingSplit, reader: TerminalReading
    ) throws {
        let text = reader.textView
        if valid {
            try #require(split.window.firstResponder === text)
            let saved = first ? "cache miss" : SharingSplit.selected
            #expect(text.accessibilitySelectedText() == saved)
            try split.fixture.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: text)
        }
        try #require(split.window.firstResponder === split.human.terminal)
        try #require(split.window.sharingSidebar?.panel?.mode == .collapsed)
    }

    @Test(arguments: [true, false])
    func aPendingFrameMustPreserveTheOtherPrintedAddress(changed: Bool) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.pair()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        try split.control("Show Terminal").performClick(nil)
        let start = "(\(id):1, \(id):"
        try await split.recipient.presentUpdate("\u{1b}[2J\u{1b}[H\(start)1-2).")
        let shell = split.human.terminal
        try #require(split.window.makeFirstResponder(shell))
        let next = changed ? "\r\u{1b}[K\(start)2)." : "\r\nWorking 2"
        split.recipient.dataReceived(slice: Array(next.utf8)[...])
        try #require(split.recipient.liveRevision != split.recipient.terminal.displayedRevision)
        try clickCitation(in: split)
        try checkPrintedPair(first: true, valid: !changed, in: split, reader: reader)
        try split.checkUndisclosed()
        try await verifyTyping(in: split, origin: shell)
    }
}
