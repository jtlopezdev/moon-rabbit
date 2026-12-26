// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func findRetainsTheFirstFailureAsTheFullHistoryTurnsOver(secondConflict: Bool) async throws {
        try await withEvidenceSplit { split in
            try await fillFailureLog(in: split)
            let view = split.human.terminal
            let events = FindInterruption()
            try await events.perform(in: view) { retrying in
                if !retrying || secondConflict {
                    split.human.dataReceived(slice: Array("\r\nFAIL new".utf8)[...])
                }
            } action: {
                split.findEvidence("FAIL", forward: true)
            }
            try await checkFailureLog(split, events: events, refused: secondConflict)
        }
    }

    private func fillFailureLog(in split: SharingSplit) async throws {
        let source = split.human
        let rows = source.terminal.rows
        let start = String(repeating: "busy\r\n", count: 10_000)
        let end = String(repeating: "\r\nbusy", count: 9_998 + rows)
        source.dataReceived(
            slice: Array(("\u{1b}[H\u{1b}[2J" + start + "FAIL one\r\nFAIL two" + end).utf8)[...])
        source.render()
        await drainTerminalCallbacks()
        try #require(source.machine.historyCount == 20_000)
        try #require(source.terminal.string.hasPrefix("busy"))
    }

    private func checkFailureLog(
        _ split: SharingSplit, events: FindInterruption, refused: Bool
    ) async throws {
        let source = split.human
        let view = source.terminal
        try #require(source.machine.historyCount == 20_000)
        try #require(events.movements == [10_000, 10_001])
        if !refused {
            try #require(events.decisions == [.retry, .apply])
            try #require(source.machine.scrolledBack == 10_001)
            return try await split.checkFoundPassage("FAIL", at: 0, prefix: "FAIL one\nFAIL two")
        }
        try #require(events.decisions == [.retry, .busy])
        for pass in 0...1 {
            if pass == 1 { await drainTerminalCallbacks() }
            #expect(!source.isScrolledBack && !source.hasTextSelection)
            #expect(view.accessibilitySelectedText() == nil)
            #expect(split.window.titlebar.ask?.isHidden == true)
            #expect(split.window.firstResponder === view)
            try split.checkUndisclosed()
        }
    }
}
