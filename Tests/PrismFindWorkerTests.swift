// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func findLeavesIntakeAndRepliesAvailable() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let study = LiveFindStudy(home: home)
        defer { study.close() }
        try await study.fill(200)
        let source = study.session
        let view = source.terminal
        let gate = FindGate(view)
        defer { gate.restore(view) }
        view.performFindPanelAction(study.item)
        try await gate.entered()
        source.dataReceived(slice: Array("\r\ntick\u{1b}[5n".utf8)[...])
        try await waitFor("a new frame during Find") {
            view.string.contains("tick") && view.displayedRevision == source.liveRevision
        }
        try await study.checkReplies(1)
        #expect(!source.hasTextSelection && !source.isScrolledBack)
        #expect(gate.decisions.isEmpty)
        try await gate.resume(view)
        #expect(gate.decisions == [.retry, .apply])
        #expect(gate.samples.count == 2 && gate.projections == 1)
        #expect(view.selectedPlainText == "FAIL" && view.string.hasPrefix("FAIL one"))
        try await study.checkReplies(0)
    }

    @Test
    func findPreservesNavigationOrderAndReportsAFullQueue() async throws {
        try await withHostedFindSplit { split in
            try await checkQueuedDirections(in: split)
            let view = split.human.terminal
            let gate = FindGate(view)
            defer { gate.restore(view) }
            split.findEvidence("one", forward: true)
            try await gate.entered()
            for _ in 0..<64 { view.performFindPanelAction(prismFindItem(.next)) }
            #expect(view.subviews.compactMap { $0 as? TerminalFindControls }.isEmpty)
            view.performFindPanelAction(prismFindItem(.previous))
            try checkFullFindQueue(in: view)
            #expect(view.liveFind?.pending == true)
            split.human.scroll(by: 1)
            try await gate.resume(view)
            #expect(gate.decisions.isEmpty && gate.projections == 1)
        }
    }

    private func checkQueuedDirections(in split: HostedFindSplit) async throws {
        let view = split.human.terminal
        try await split.displayEvidence("one one one", until: "one one one")
        let gate = FindGate(view)
        defer { gate.restore(view) }
        split.findEvidence("one", forward: true)
        try await gate.entered()
        for forward in [true, true, false] { split.findEvidence("one", forward: forward) }
        #expect(gate.samples.count == 1 && !split.human.hasTextSelection)
        try await gate.resume(view)
        let hits = gate.samples.dropFirst() + [view.selectedRange()]
        #expect(hits.map(\.location) == [0, 4, 8, 4])
        #expect(hits.allSatisfy { $0.length == 3 })
        #expect(gate.decisions == Array(repeating: .apply, count: 4))
        #expect(split.recipient.process.sendCount == 0)
    }

    private func checkFullFindQueue(in view: PrismTerminalView) throws {
        view.layoutSubtreeIfNeeded()
        let bar = try #require(view.subviews.compactMap { $0 as? TerminalFindControls }.first)
        let label = try #require(visibleFindFeedback(in: bar).first)
        let message = "Find is busy. Try again."
        #expect(label.stringValue == message)
        let children = try #require(view.accessibilityChildren() as? [NSCell])
        #expect(children.contains { $0.accessibilityValue() as? String == message })
        try expectFindFeedbackFits(label, in: bar)
        try expectFeedbackContrast(label, in: bar)
    }

    @Test
    func editingFindReplacesObsoleteWorkAndNavigation() async throws {
        try await withHostedFindSplit { split in
            let view = split.human.terminal
            let gate = FindGate(view)
            defer { gate.restore(view) }
            let field = try openHeldFind(view)
            try await gate.entered()
            try chooseFindItem("Find Next", in: field)
            try replaceFindQuery("[", in: field)
            try chooseFindItem("Regular Expression", in: field)
            try replaceFindQuery("r.ady", in: field)
            #expect(gate.projections == 1 && gate.decisions.isEmpty)
            try await gate.resume(view)
            #expect(gate.projections == 2 && gate.decisions == [.apply])
            #expect(view.selectedPlainText == "ready")
            #expect(field.currentEditor() === split.window.firstResponder)
        }
    }

    func openHeldFind(_ view: PrismTerminalView) throws -> NSSearchField {
        view.performFindPanelAction(prismFindItem(.showFindPanel))
        let bar = try #require(view.subviews.compactMap { $0 as? TerminalFindControls }.first)
        let field = try #require(findSearchField(in: bar))
        try replaceFindQuery("old", in: field)
        return field
    }
}
