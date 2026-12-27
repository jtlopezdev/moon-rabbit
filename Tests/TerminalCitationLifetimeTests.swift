// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [true, false])
    func sharedIDsStayReservedAfterClosingTheirReading(close: Bool) async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let delegate = fixture.app.delegate
        var sequence: [UInt32] = [0x0000_ABCD, 0x0000_ABCD, 0xFFFF_FFFF]
        delegate.readers = TerminalReadingWindows(nextNumber: { sequence.removeFirst() })
        let session = try await fixture.ready("Café 🐇")
        let first = try fixture.shareAndResume()
        try #require(first.sharing?.excerpt.id == "MR0000ABCD")
        if close { first.close() }
        let second = try openNextReading("retry later", in: session, fixture: fixture)
        let old = delegate.readers.resolve("MR0000ABCD:1")
        let new = delegate.readers.resolve("MRFFFFFFFF:1")
        #expect(second.sharing?.excerpt.id == "MRFFFFFFFF")
        #expect(old?.0 === (close ? nil : first))
        #expect(new?.0 === second)
        #expect(session.process.sendCount == 0)
    }

    private func openNextReading(
        _ text: String, in session: PrismSession, fixture: SelectionFixture
    ) throws -> TerminalReading {
        let pane = session.terminal
        try #require(pane.window?.makeFirstResponder(pane) == true)
        pane.setSelectedRange((pane.string as NSString).range(of: text))
        return try fixture.open("Ask About Selection…")
    }
}

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func closedCitationKeepsTheNextKeyInTheShell(otherOpen: Bool) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.pair()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        reader.close()
        if otherOpen {
            _ = try openNextReading("cache miss", in: split.human, fixture: fixture)
            try split.control("Show Terminal").performClick(nil)
        }
        try await split.recipient.presentUpdate("\u{1b}[2J\u{1b}[H[\(id):2] earlier reply")
        try #require(split.window.makeFirstResponder(split.human.view))
        try clickCitation(in: split)
        try split.checkUndisclosed()
        try await checkShellKeystroke(split)
    }

    private func checkShellKeystroke(_ split: SharingSplit) async throws {
        let focused = try #require(split.window.firstResponder as? NSTextView)
        let command = Data((SharingSplit.command + "x").utf8)
        #expect(focused === split.human.view)
        try split.fixture.app.type("x", keyCode: UInt16(kVK_ANSI_X), in: focused)
        try await waitFor("the next key at one of the two synthetic children") {
            try Data(contentsOf: split.input) == command || !Data(contentsOf: split.bytes).isEmpty
        }
        #expect(try Data(contentsOf: split.input) == command)
        #expect(try Data(contentsOf: split.bytes).isEmpty)
        #expect(split.fixture.board.changeCount == split.changes)
    }

    @Test
    func unknownReferenceKeepsOrdinaryClickBehavior() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.pair()
        try await split.recipient.presentUpdate("\u{1b}[2J\u{1b}[H[MR0000ABCD:2] unknown")
        try #require(split.window.firstResponder === split.human.view)
        try clickCitation(in: split)
        try split.checkUndisclosed()
        #expect(split.window.firstResponder === split.recipient.view)
        #expect(split.window.sharingSidebar == nil)
    }
}
