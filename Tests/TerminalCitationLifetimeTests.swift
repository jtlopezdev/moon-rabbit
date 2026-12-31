// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [true, false])
    func sharedIDsStayReservedAfterClosingTheirReading(close: Bool) async throws {
        let fixture = SelectionFixture().scoped()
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
        pane.selectOccurrence(text)
        return try fixture.open("Ask About Selection…")
    }

    @Test(arguments: [false, true])
    func closedCitationKeepsTheNextKeyInTheShell(otherOpen: Bool) async throws {
        let split = try await pairedSplit()
        let reader = try split.fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        reader.close()
        if otherOpen {
            _ = try openNextReading("cache miss", in: split.human, fixture: split.fixture)
            try split.perform(.control("Show Terminal"))
        }
        try await split.recipient.presentUpdate("\u{1b}[2J\u{1b}[H[\(id):2] earlier reply")
        try #require(split.window.makeFirstResponder(split.human.view))
        try split.clickCitation()
        try split.checkUndisclosed()
        try await split.checkShellKeystroke()
    }

    @Test
    func unknownReferenceKeepsOrdinaryClickBehavior() async throws {
        let split = try await pairedSplit()
        try await split.recipient.presentUpdate("\u{1b}[2J\u{1b}[H[MR0000ABCD:2] unknown")
        try #require(split.window.firstResponder === split.human.view)
        try split.clickCitation()
        try split.checkUndisclosed()
        #expect(split.window.firstResponder === split.recipient.view)
        #expect(split.window.sharingSidebar == nil)
    }
}

extension SharingSplit {
    fileprivate func checkShellKeystroke() async throws {
        let focused = try #require(window.firstResponder as? NSTextView)
        let command = Data((SharingSplit.command + "x").utf8)
        #expect(focused === human.view)
        try app.type(.x, in: focused)
        try await waitFor("the next key at one of the two synthetic children") {
            try Data(contentsOf: input) == command || !Data(contentsOf: bytes).isEmpty
        }
        #expect(try Data(contentsOf: input) == command)
        #expect(try Data(contentsOf: bytes).isEmpty)
        #expect(clipboardUnchanged)
    }
}
