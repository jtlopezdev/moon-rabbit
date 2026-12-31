// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [EvidenceDraw.quiet, .beforeFind, .pending], [false, true])
    func findCannotAttachTheFollowingRun(_ draw: EvidenceDraw, forward: Bool) async throws {
        try await withEvidenceSplit { split in
            let source = split.human
            let view = source.terminal
            let busy = Array(repeating: "busy", count: view.rows - 1)
            let frame = (["FAIL one", "PASS two"] + busy).joined(separator: "\r\n")
            try await split.displayEvidence(frame, until: "PASS two")
            try await waitFor("one history row") { view.string.hasPrefix("PASS two") }
            try #require(view.displayedRevision == source.liveRevision)
            if draw != .quiet { source.dataReceived(slice: Array("\r\ntick".utf8)[...]) }
            if draw == .beforeFind { source.render() }
            try #require((view.displayedRevision != source.liveRevision) == (draw == .pending))
            split.findEvidence("FAIL", forward: forward)
            try await split.checkFoundPassage("FAIL", at: 0, prefix: "FAIL one")
        }
    }

    enum EvidenceDraw { case quiet, beforeFind, pending }

    @Test
    func aFullHistoryCannotReplaceAnEvictedFailureWithAPassingRow() async throws {
        try await withEvidenceSplit { split in
            let source = split.human
            let view = source.terminal
            let passing = "\r\nPASS two"
            let log = "FAIL one" + String(repeating: passing, count: 19_999 + view.rows)
            source.dataReceived(slice: Array(("\u{1b}[H\u{1b}[2J" + log).utf8)[...])
            source.render()
            try #require(source.machine.historyCount == 20_000)
            try #require(view.string.hasPrefix("PASS two"))
            await drainTerminalCallbacks()
            try await split.checkEviction(next: passing)
        }
    }

    @Test
    func closingThePaneDiscardsTheSampleAndDoesNotCreateAnother() async throws {
        let (_, session) = try await SelectionFixture().select()
        let sample = try #require(session.findSource())
        session.close()
        #expect(sample.commit(1, false) == nil)
        #expect(session.findSource() == nil)
    }
}

extension SharingSplit {
    fileprivate func checkEviction(next: String) async throws {
        let source = human
        let view = source.terminal
        let before = view.string
        try #require(fixture.board.setString("sentinel", forType: .string))
        let count = fixture.board.changeCount
        let interruption = try await FindInterruption("FAIL", in: self, output: next)
        #expect(interruption.decisions == [.retry, .apply])
        #expect(interruption.movements == [20_000, 0])
        for pass in 0..<2 {
            if pass == 1 { await drainTerminalCallbacks() }
            #expect(source.machine.historyCount == 20_000)
            #expect(view.string == before)
            #expect(!source.hasTextSelection && !source.isScrolledBack)
            #expect(window.titlebar.ask?.isHidden == true)
            #expect(fixture.board.changeCount == count)
            #expect(fixture.board.string(forType: .string) == "sentinel")
        }
    }
}
