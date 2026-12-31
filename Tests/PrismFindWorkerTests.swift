// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func findLeavesIntakeAndRepliesAvailable() async throws {
        let home = try temporaryHome()
        let study = LiveFindStudy(home: home)
        defer { study.close() }
        try await study.fill(200)
        let source = study.session
        let view = source.terminal
        try await view.whileFinding(view.performFindPanelAction(study.item)) { gate, _ in
            source.receive("\r\ntick\u{1b}[5n")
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
    }

    @Test
    func findPreservesNavigationOrderAndReportsAFullQueue() async throws {
        try await withHostedFindSplit { split in
            try await checkQueuedDirections(in: split)
            let view = split.human.terminal
            try await view.whileFinding(split.findEvidence("one", forward: true)) { gate, _ in
                for _ in 0..<64 { view.findAction(.next) }
                #expect(view.findBar == nil)
                view.findAction(.previous)
                try checkFullFindQueue(in: view)
                #expect(view.liveFind?.pending == true)
                split.human.scroll(by: 1)
                try await gate.resume(view)
                #expect(gate.decisions.isEmpty && gate.projections == 1)
            }
        }
    }

    private func checkQueuedDirections(in split: HostedFindSplit) async throws {
        let view = split.human.terminal
        try await split.displayEvidence("one one one", until: "one one one")
        try await view.whileFinding(split.findEvidence("one", forward: true)) { gate, _ in
            for forward in [true, true, false] { split.findEvidence("one", forward: forward) }
            #expect(gate.samples.count == 1 && !split.human.hasTextSelection)
            try await gate.resume(view)
            let hits = gate.samples.dropFirst() + [view.selectedRange()]
            #expect(hits.map(\.location) == [0, 4, 8, 4])
            #expect(hits.allSatisfy { $0.length == 3 })
            #expect(gate.decisions == Array(repeating: .apply, count: 4))
            #expect(split.recipient.process.sendCount == 0)
        }
    }

    private func checkFullFindQueue(in view: PrismTerminalView) throws {
        view.layoutSubtreeIfNeeded()
        let bar = try #require(view.findBar)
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
            try await view.whileFinding(try openHeldFind(view)) { gate, field in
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
    }

    func openHeldFind(_ view: PrismTerminalView) throws -> NSSearchField {
        view.findAction(.showFindPanel)
        let bar = try #require(view.findBar)
        let field = try #require(findSearchField(in: bar))
        try replaceFindQuery("old", in: field)
        return field
    }
}
