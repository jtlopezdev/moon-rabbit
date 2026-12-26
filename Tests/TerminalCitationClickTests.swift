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
