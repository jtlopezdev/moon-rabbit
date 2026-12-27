// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import MoonPrism
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func findRecomputesBeforeMovingToARepeatedFailure(forward: Bool) async throws {
        try await withEvidenceSplit { split in
            let subject = split.human
            try await prepareBusyPage(in: split, next: "FAIL two")
            let interruption = FindInterruption()
            try await interruption.perform(in: subject.terminal) { retrying in
                if !retrying { subject.dataReceived(slice: Array("\r\ntick".utf8)[...]) }
            } action: {
                split.findEvidence("FAIL", forward: forward)
            }
            #expect(interruption.decisions == [.retry, .apply])
            #expect(interruption.movements == (forward ? [1, 2] : [0, 1]))
            try await split.checkFoundPassage(
                "FAIL", at: 0, prefix: forward ? "FAIL one" : "FAIL two")
        }
    }

    @Test
    func twoConflictsLeaveNoActionableHitOrMovement() async throws {
        try await withEvidenceSplit { split in
            let source = split.human
            let view = source.terminal
            try await prepareBusyPage(in: split, next: "PASS two")
            split.findEvidence("PASS", forward: true)
            try #require(view.selectedPlainText == "PASS")
            let interruption = FindInterruption()
            try await interruption.perform(in: view) { _ in
                source.dataReceived(slice: Array("\r\ntick".utf8)[...])
            } action: {
                split.findEvidence("FAIL", forward: true)
            }
            try await checkDeclinedSearch(interruption, in: split)
            split.findEvidence("FAIL", forward: true)
            try await split.checkFoundPassage("FAIL", at: 0, prefix: "FAIL one")
        }
    }

    private func prepareBusyPage(in split: SharingSplit, next: String) async throws {
        let view = split.human.terminal
        let rows = ["FAIL one", next] + Array(repeating: "busy", count: view.rows - 1)
        try await split.displayEvidence(rows.joined(separator: "\r\n"), until: "busy")
        try await waitFor("the second row to reach the top") {
            view.string.hasPrefix(next) && view.displayedRevision == split.human.liveRevision
        }
        try #require(split.human.machine.historyCount == 1)
    }

    private func checkDeclinedSearch(_ events: FindInterruption, in split: SharingSplit)
        async throws
    {
        let view = split.human.terminal
        try #require(events.decisions == [.retry, .busy])
        #expect(events.movements == [1, 2])
        let bar = try #require(view.subviews.compactMap { $0 as? TerminalFindControls }.first)
        let field = try #require(findSearchField(in: bar))
        let notice = "Output changed. Find again."
        for pass in 0..<2 {
            if pass == 1 { await drainTerminalCallbacks() }
            #expect(!split.human.isScrolledBack && !split.human.hasTextSelection)
            #expect(split.window.firstResponder === view)
            #expect(!bar.isHidden && field.stringValue == "FAIL")
            #expect(visibleFindFeedback(in: bar).map(\.stringValue) == [notice])
            let children = try #require(view.accessibilityChildren() as? [NSCell])
            #expect(children.contains { $0.accessibilityValue() as? String == notice })
            #expect(split.window.titlebar.ask?.isHidden == true)
            try split.checkUndisclosed()
        }
    }

    @Test(arguments: [false, true])
    func anUnchangedRowCountCannotAuthorizeAFind(missing: Bool) async throws {
        try await withEvidenceSplit { split in
            let source = split.human
            let view = source.terminal
            let first = missing ? "FAIL" : "PASS"
            let last = missing ? "PASS" : "FAIL"
            try await split.displayEvidence(first, until: first)
            let interruption = FindInterruption()
            try await interruption.perform(in: view) { retrying in
                if !retrying { source.dataReceived(slice: Array(("\r" + last).utf8)[...]) }
            } action: {
                split.findEvidence("FAIL", forward: true)
            }
            #expect(interruption.decisions == [.retry, .apply])
            #expect(interruption.movements == [0, 0])
            try await checkChangedCell(in: split, missing: missing)
        }
    }

    private func checkChangedCell(in split: SharingSplit, missing: Bool) async throws {
        let view = split.human.terminal
        for pass in 0..<2 {
            if pass == 1 { await drainTerminalCallbacks() }
            #expect(view.string.hasPrefix(missing ? "PASS" : "FAIL"))
            #expect(view.accessibilitySelectedText() == (missing ? nil : "FAIL"))
            #expect(split.human.hasTextSelection == !missing)
            try split.checkUndisclosed()
        }
    }
}

struct PrismFindFrameTests {
    @Test
    func intakeAfterAcceptanceCannotChangeTheReturnedFrame() throws {
        let size = try #require(LiveSize(columns: 8, rows: 2))
        var state = PrismState(machine: LiveSession(size: size))
        try #require(state.machine.start() == true)
        _ = state.machine.receive(Array("FAIL one\r\nPASS two\r\nbusy".utf8)[...])
        let sample = state.mutation
        let (result, frame) = state.acceptFind(sample, scroll: 1, retrying: false, displayed: nil)
        let accepted = try #require(frame)
        _ = state.machine.receive(Array("\u{1b}[2Jreplacement".utf8)[...])
        #expect(result == .apply)
        #expect(accepted.machine.scrolledBack == 1)
        #expect(accepted.machine.viewport()[0].map(\.text).joined() == "FAIL one")
        #expect(accepted.machine.export() != state.machine.export())
        #expect(accepted.machine.scrolledBack != state.machine.scrolledBack)
    }

    @Test
    func evenANonprintingMutationRetiresTheObservation() throws {
        let size = try #require(LiveSize(columns: 8, rows: 2))
        var state = PrismState(machine: LiveSession(size: size))
        try #require(state.machine.start() == true)
        let sampled = state.mutation
        _ = state.machine.receive([27, 91])
        let before = state.acceptFind(sampled, scroll: 0, retrying: false, displayed: nil)
        #expect(before.0 == .retry && before.1 == nil)
        let current = state.mutation
        let display = state.frame()
        let accepted = state.acceptFind(
            current, scroll: 0, retrying: true, displayed: display.revision)
        #expect(accepted.0 == .apply && accepted.1 == nil)
        #expect(state.revision == display.revision)
    }

    @Test
    func losingTheOnlyHitCanLeaveAllVisibleCellsUnchanged() throws {
        let size = try #require(LiveSize(columns: 8, rows: 2))
        var state = PrismState(machine: LiveSession(size: size, historyLimit: 1))
        try #require(state.machine.start() == true)
        _ = state.machine.receive(Array("FAIL one\r\nPASS two\r\nPASS two".utf8)[...])
        let old = state.frame()
        let version = state.mutation
        _ = state.machine.receive(Array("\r\nPASS two".utf8)[...])
        #expect(old.machine.viewport() == state.machine.viewport())
        #expect(old.machine.historyCount == state.machine.historyCount)
        #expect(old.machine.viewportJoins == state.machine.viewportJoins)
        #expect(!state.machine.export().contains("FAIL"))
        let stale = state.acceptFind(version, scroll: 1, retrying: true, displayed: old.revision)
        #expect(stale.0 == .busy && stale.1 == nil)
        #expect(state.machine.scrolledBack == 0)
    }
}
