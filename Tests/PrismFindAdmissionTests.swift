// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import MoonPrism

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [(false, false), (true, false), (true, true)])
    func findTracksRepeatedFailures(forward: Bool, secondConflict: Bool) async throws {
        try await withEvidenceSplit { split in
            try await split.prepareBusyPage(selected: secondConflict)
            let events = try await FindInterruption(
                "FAIL", in: split, output: "\r\ntick", forward: forward,
                repeatOnRetry: secondConflict)
            if secondConflict {
                try await split.checkDeclinedSearch(events)
                split.findEvidence("FAIL", forward: true)
            } else {
                #expect(events.decisions == [.retry, .apply])
                #expect(events.movements == (forward ? [1, 2] : [0, 1]))
            }
            try await split.checkFoundPassage(
                "FAIL", at: 0, prefix: forward ? "FAIL one" : "FAIL two")
        }
    }

    @Test(arguments: [false, true])
    func anUnchangedRowCountCannotAuthorizeAFind(missing: Bool) async throws {
        try await withEvidenceSplit { split in
            let first = missing ? "FAIL" : "PASS"
            let last = missing ? "PASS" : "FAIL"
            try await split.displayEvidence(first, until: first)
            let interruption = try await FindInterruption("FAIL", in: split, output: "\r" + last)
            #expect(interruption.decisions == [.retry, .apply])
            #expect(interruption.movements == [0, 0])
            try await split.checkChangedCell(missing: missing)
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

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func findRetainsTheFirstFailureAsTheFullHistoryTurnsOver(secondConflict: Bool) async throws {
        try await withEvidenceSplit { split in
            try await split.fillFailureLog()
            let events = try await FindInterruption(
                "FAIL", in: split, output: "\r\nFAIL new", repeatOnRetry: secondConflict)
            try await split.checkFailureLog(events: events, refused: secondConflict)
        }
    }
}

extension SharingSplit {
    fileprivate func prepareBusyPage(selected: Bool) async throws {
        let next = selected ? "PASS two" : "FAIL two"
        let view = human.terminal
        let rows = ["FAIL one", next] + Array(repeating: "busy", count: view.rows - 1)
        try await displayEvidence(rows.joined(separator: "\r\n"), until: "busy")
        try await waitFor("the second row to reach the top") {
            view.string.hasPrefix(next) && view.displayedRevision == human.liveRevision
        }
        try #require(human.machine.historyCount == 1)
        if selected {
            findEvidence("PASS", forward: true)
            try #require(human.terminal.selectedPlainText == "PASS")
        }
    }

    fileprivate func checkDeclinedSearch(_ events: FindInterruption) async throws {
        let view = human.terminal
        try #require(events.decisions == [.retry, .busy])
        #expect(events.movements == [1, 2])
        let bar = try #require(view.findBar)
        let field = try #require(findSearchField(in: bar))
        let notice = "Output changed. Find again."
        for pass in 0..<2 {
            if pass == 1 { await drainTerminalCallbacks() }
            #expect(!human.isScrolledBack && !human.hasTextSelection)
            #expect(window.firstResponder === view)
            #expect(!bar.isHidden && field.stringValue == "FAIL")
            #expect(visibleFindFeedback(in: bar).map(\.stringValue) == [notice])
            let children = try #require(view.accessibilityChildren() as? [NSCell])
            #expect(children.contains { $0.accessibilityValue() as? String == notice })
            #expect(window.titlebar.ask?.isHidden == true)
            try checkUndisclosed()
        }
    }

    fileprivate func checkChangedCell(missing: Bool) async throws {
        let view = human.terminal
        for pass in 0..<2 {
            if pass == 1 { await drainTerminalCallbacks() }
            #expect(view.string.hasPrefix(missing ? "PASS" : "FAIL"))
            #expect(view.accessibilitySelectedText() == (missing ? nil : "FAIL"))
            #expect(human.hasTextSelection == !missing)
            try checkUndisclosed()
        }
    }

    fileprivate func fillFailureLog() async throws {
        let source = human
        let rows = source.terminal.rows
        let start = String(repeating: "busy\r\n", count: 10_000)
        let end = String(repeating: "\r\nbusy", count: 9_998 + rows)
        source.receive("\u{1b}[H\u{1b}[2J" + start + "FAIL one\r\nFAIL two" + end)
        source.render()
        await drainTerminalCallbacks()
        try #require(source.machine.historyCount == 20_000)
        try #require(source.terminal.string.hasPrefix("busy"))
    }

    fileprivate func checkFailureLog(events: FindInterruption, refused: Bool) async throws {
        let source = human
        let view = source.terminal
        try #require(source.machine.historyCount == 20_000)
        try #require(events.movements == [10_000, 10_001])
        if !refused {
            try #require(events.decisions == [.retry, .apply])
            try #require(source.machine.scrolledBack == 10_001)
            return try await checkFoundPassage("FAIL", at: 0, prefix: "FAIL one\nFAIL two")
        }
        try #require(events.decisions == [.retry, .busy])
        for pass in 0...1 {
            if pass == 1 { await drainTerminalCallbacks() }
            #expect(!source.isScrolledBack && !source.hasTextSelection)
            #expect(view.accessibilitySelectedText() == nil)
            #expect(window.titlebar.ask?.isHidden == true)
            #expect(window.firstResponder === view)
            try checkUndisclosed()
        }
    }
}
