// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: FindChange.allCases)
    func aLaterActionOwnsTheTerminalDuringFind(_ change: FindChange) async throws {
        try await withHostedFindSplit { split in
            let view = split.human.terminal
            let log = "old" + String(repeating: "\r\nnew", count: view.rows + 2)
            try await split.displayEvidence(log, until: "new")
            try await waitFor("previous result in history") { view.string.hasPrefix("new") }
            try await view.whileFinding(split.findEvidence("old", forward: true)) { gate, _ in
                split.findEvidence("old", forward: false)
                try interruptFind(change, in: split)
                try await verifyInterruption(gate, in: split, change: change)
            }
        }
    }

    private func interruptFind(_ change: FindChange, in split: HostedFindSplit) throws {
        let source = split.human
        let view = source.terminal
        switch change {
        case .selection: view.setAccessibilitySelectedTextRange(NSRange(0..<3))
        case .focus, .roundTrip:
            try split.app.focusOtherPane()
            try #require(split.window.firstResponder === split.recipient.terminal)
            if change == .roundTrip {
                try split.app.focusOtherPane()
            }
        case .session(let event): event.apply(to: source)
        }
    }

    private func verifyInterruption(_ gate: FindGate, in split: HostedFindSplit, change: FindChange)
        async throws
    {
        let view = split.human.terminal
        let responder = split.window.firstResponder
        let offset = split.human.machine.scrolledBack
        let chosen = change == .selection ? "new" : nil
        if change == .session(.scroll) { try #require(offset == 1) }
        for pass in 0..<2 {
            if pass == 1 { try await gate.resume(view) }
            #expect(view.selectedPlainText == chosen)
            #expect(split.human.machine.scrolledBack == offset)
            #expect(split.window.firstResponder === responder)
            #expect(gate.decisions.isEmpty && gate.samples.count == 1)
            #expect(view.findBar == nil)
        }
    }

    @Test(arguments: [false, true])
    func aKeyDuringOrAfterDismissingFindStaysInTheChild(dismiss: Bool) async throws {
        try await withHostedFindSplit { split in
            let view = split.human.terminal
            let before = split.human.process.sendCount
            let gate = FindGate(view)
            defer { gate.restore(view) }
            try await startAndDismissIfNeeded(dismiss, in: split, gate: gate)
            try #require(split.human.process.sendCount == before)
            try #require(split.window.firstResponder === view)
            try view.press("z", code: kVK_ANSI_Z, window: split.window)
            try await waitFor("the original job to echo z") { view.string.hasPrefix("readyz") }
            try await gate.resume(view)
            #expect(view.selectedPlainText == nil && gate.decisions.isEmpty)
            #expect(split.human.process.sendCount == before + 1)
            #expect(split.window.firstResponder === view)
        }
    }

    private func startAndDismissIfNeeded(_ dismiss: Bool, in split: HostedFindSplit, gate: FindGate)
        async throws
    {
        let view = split.human.terminal
        if dismiss {
            let field = try openHeldFind(view)
            try await gate.entered()
            try chooseFindItem("Done", in: field)
            #expect(view.accessibilityChildren()?.isEmpty == true)
        } else {
            split.findEvidence("ready", forward: true)
            try await gate.entered()
        }
    }

    @Test
    func aLocalMousePressRetiresAPendingFind() async throws {
        let fixture = try PrismDragFixture.showing("ID42")
        let view = fixture.view
        view.findPasteboard = fixture.board
        view.searchRows(("ID42", 0, false, false))
        try await view.whileFinding(view.findAction(.next)) { gate, _ in
            try fixture.window.click(view)
            try await gate.resume(view)
            #expect(gate.decisions.isEmpty)
            fixture.expectBoard()
            fixture.expectSelection(nil)
        }
    }
}

enum FindChange: Equatable {
    case selection, focus, roundTrip
    case session(SessionChange)

    enum SessionChange: CaseIterable {
        case clear, scroll, resize, close

        @MainActor
        func apply(to source: PrismSession) {
            let view = source.terminal
            switch self {
            case .clear: source.clearScrollback()
            case .scroll: source.scroll(by: 1)
            case .resize: source.resize(columns: view.columns + 1, rows: view.rows)
            case .close: source.close()
            }
        }
    }

    static let allCases =
        [FindChange.selection, .focus, .roundTrip]
        + SessionChange.allCases.map(FindChange.session)
}

extension TerminalWindowTests {
    @Test(arguments: [true, false])
    func losingTheFieldCannotInstallFeedbackOrMoveTheChild(returnToField: Bool) async throws {
        try await withHostedFindSplit { split in
            let view = split.human.terminal
            try await view.whileFinding(try openHeldFind(view)) { gate, field in
                try #require(split.window.makeFirstResponder(split.recipient.terminal))
                if returnToField { try #require(split.window.makeFirstResponder(field)) }
                let owner = split.window.firstResponder
                try await gate.resume(view)
                #expect(gate.decisions.isEmpty && split.window.firstResponder === owner)
                #expect(view.selectedPlainText == nil && !split.human.isScrolledBack)
                #expect(visibleFindFeedback(in: view).isEmpty)
            }
        }
    }

    @Test(arguments: [false, true])
    func aLateSearchCannotFollowAReattachedViewOrReplacedSession(replaceSession: Bool) async throws
    {
        let fixture = try PrismDragFixture().scoped()
        let view = fixture.view
        view.findPasteboard = fixture.board
        try await view.whileFinding(view.findAction(.next)) { gate, _ in
            let replacement = replaceSession ? PrismSession(frame: view.frame) : nil
            defer { replacement?.close() }
            if let replacement {
                view.fileSession = replacement
            } else {
                fixture.window.contentView = NSView(frame: view.frame)
                #expect(view.window == nil)
                fixture.window.contentView = view
                try #require(fixture.window.makeFirstResponder(view))
            }
            try await gate.resume(view)
            #expect(gate.decisions.isEmpty)
            #expect(fixture.window.firstResponder === view)
            fixture.expectBoard()
        }
    }
}

struct PrismFindRegexTests {
    @Test(arguments: [("xxy", false, 2_000), (#"\b\w+\b"#, true, 20_000)])
    func cancelledSearchCannotAdvance(_ pattern: String, regex: Bool, lines: Int) async throws {
        let text = regex ? "one two three" : String(repeating: "x", count: 60)
        var rows = Array(repeating: (text, 0, false, false), count: lines)
        if !regex { rows[lines - 1].0 = "xxY" }
        let page = PrismFindDocument(rows: rows, first: rows.count - 24, height: 24)
        let options = TerminalFindOptions(regex: regex)
        let result = try page.find(pattern, settings: options, forward: !regex, after: nil)
        if regex {
            #expect(result?.selection.length == 5)
        } else {
            #expect(result?.selection == NSRange(location: 23 * 61, length: 3))
            #expect(result?.scroll == 0)
        }
        let job = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try page.find(pattern, settings: options, forward: !regex, after: nil)
        }
        let cancelled = try await job.value
        #expect(cancelled == nil)
    }
}
