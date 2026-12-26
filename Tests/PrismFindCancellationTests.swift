// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: FindChange.allCases)
    func aLaterActionOwnsTheTerminalDuringFind(_ change: FindChange) async throws {
        try await withEvidenceSplit { split in
            let view = split.human.terminal
            let log = "old" + String(repeating: "\r\nnew", count: view.rows + 2)
            try await split.displayEvidence(log, until: "new")
            try await waitFor("previous result in history") { view.string.hasPrefix("new") }
            let gate = FindGate(view)
            defer { gate.restore(view) }
            split.findEvidence("old", forward: true)
            try await gate.entered()
            split.findEvidence("old", forward: false)
            try interruptFind(change, in: split)
            try await verifyInterruption(gate, in: split, change: change)
        }
    }

    private func interruptFind(_ change: FindChange, in split: SharingSplit) throws {
        let source = split.human
        let view = source.terminal
        switch change {
        case .selection: view.setAccessibilitySelectedTextRange(NSRange(location: 0, length: 3))
        case .focus, .roundTrip:
            try split.fixture.app.pressFocusPaneShortcut(in: split.window)
            try #require(split.window.firstResponder === split.recipient.terminal)
            if change == .roundTrip {
                try split.fixture.app.pressFocusPaneShortcut(in: split.window)
            }
        case .session(let event): event.apply(to: source)
        }
    }

    private func verifyInterruption(_ gate: FindGate, in split: SharingSplit, change: FindChange)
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
            #expect(view.subviews.compactMap { $0 as? TerminalFindControls }.isEmpty)
        }
    }

    @Test(arguments: [false, true])
    func aKeyDuringOrAfterDismissingFindStaysInTheChild(dismiss: Bool) async throws {
        try await withEvidenceSplit { split in
            let view = split.human.terminal
            let before = split.human.process.sendCount
            let gate = FindGate(view)
            defer { gate.restore(view) }
            try await startAndDismissIfNeeded(dismiss, in: split, gate: gate)
            try #require(split.human.process.sendCount == before)
            try #require(split.window.firstResponder === view)
            view.keyDown(with: try prismKey("z", code: kVK_ANSI_Z, window: split.window))
            try await waitFor("the original job to echo z") { view.string.hasPrefix("readyz") }
            try await gate.resume(view)
            #expect(view.selectedPlainText == nil && gate.decisions.isEmpty)
            #expect(split.human.process.sendCount == before + 1)
            #expect(split.window.firstResponder === view)
        }
    }

    private func startAndDismissIfNeeded(_ dismiss: Bool, in split: SharingSplit, gate: FindGate)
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
        let fixture = try PrismDragFixture()
        defer { fixture.close() }
        let view = fixture.view
        fixture.show("ID42")
        view.findPasteboard = fixture.board
        view.useFindDocument {
            PrismFindDocument(rows: [("ID42", 0, false, false)], first: 0, height: 1)
        }
        let gate = FindGate(view)
        defer { gate.restore(view) }
        view.performFindPanelAction(prismFindItem(.next))
        try await gate.entered()
        try fixture.window.click(view)
        try await gate.resume(view)
        #expect(gate.decisions.isEmpty)
        fixture.expectBoard()
        fixture.expectSelection(nil)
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
