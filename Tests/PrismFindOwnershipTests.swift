// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [true, false])
    func losingTheFieldCannotInstallFeedbackOrMoveTheChild(returnToField: Bool) async throws {
        try await withHostedFindSplit { split in
            let view = split.human.terminal
            let gate = FindGate(view)
            defer { gate.restore(view) }
            let field = try openHeldFind(view)
            try await gate.entered()
            try #require(split.window.makeFirstResponder(split.recipient.terminal))
            if returnToField { try #require(split.window.makeFirstResponder(field)) }
            let owner = split.window.firstResponder
            try await gate.resume(view)
            #expect(gate.decisions.isEmpty && split.window.firstResponder === owner)
            #expect(view.selectedPlainText == nil && !split.human.isScrolledBack)
            #expect(visibleFindFeedback(in: view).isEmpty)
        }
    }

    @Test
    func aClosedWindowCannotReattachALateSearch() async throws {
        let fixture = try PrismDragFixture()
        defer { fixture.close() }
        let view = fixture.view
        view.findPasteboard = fixture.board
        let gate = FindGate(view)
        defer { gate.restore(view) }
        view.performFindPanelAction(prismFindItem(.next))
        try await gate.entered()
        let replacement = NSView(frame: view.frame)
        fixture.window.contentView = replacement
        #expect(view.window == nil)
        fixture.window.contentView = view
        try #require(fixture.window.makeFirstResponder(view))
        try await gate.resume(view)
        #expect(gate.decisions.isEmpty)
        fixture.expectBoard()
    }

    @Test
    func aLateSearchCannotFollowAReplacedSession() async throws {
        let fixture = try PrismDragFixture()
        defer { fixture.close() }
        let view = fixture.view
        view.findPasteboard = fixture.board
        let gate = FindGate(view)
        defer { gate.restore(view) }
        view.performFindPanelAction(prismFindItem(.next))
        try await gate.entered()
        let replacement = PrismSession(frame: view.frame)
        defer { replacement.close() }
        view.fileSession = replacement
        try await gate.resume(view)
        #expect(gate.decisions.isEmpty)
        #expect(fixture.window.firstResponder === view)
        fixture.expectBoard()
    }
}

struct PrismFindRegexTests {
    @Test
    func literalProgressCannotHideAMatchOrAdvanceAfterCancellation() async throws {
        var rows = Array(
            repeating: (String(repeating: "x", count: 60), 0, false, false), count: 2_000)
        rows[1_999] = ("xxY", 0, false, false)
        let page = PrismFindDocument(rows: rows, first: rows.count - 24, height: 24)
        let options = TerminalFindOptions()
        let result = try page.find("xxy", settings: options, forward: true, after: nil)
        #expect(result?.selection == NSRange(location: 23 * 61, length: 3))
        #expect(result?.scroll == 0)
        let job = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try page.find("xxy", settings: options, forward: true, after: nil)
        }
        let cancelled = try await job.value
        #expect(cancelled == nil)
    }

    @Test
    func stopBeforeEnumeratingTheRemainingHistory() async throws {
        let rows = Array(repeating: ("one two three", 0, false, false), count: 20_000)
        let page = PrismFindDocument(rows: rows, first: rows.count - 24, height: 24)
        let pattern = #"\b\w+\b"#
        let options = TerminalFindOptions(regex: true)
        let last = try page.find(pattern, settings: options, forward: false, after: nil)
        #expect(last?.selection.length == 5)
        let job = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try page.find(pattern, settings: options, forward: false, after: nil)
        }
        let cancelled = try await job.value
        #expect(cancelled == nil)
    }
}
