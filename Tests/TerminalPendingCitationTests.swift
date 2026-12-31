// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    enum PendingCitation: String, CaseIterable {
        case selected = "\rWorking 2"
        case substituted = "\u{1b}[H[<id>:2-2]"
        case timer = "\rTime 2"
        case moved = "\u{1b}[H\u{1b}[2K  (<id>:2)."
        case replaced = "\u{1b}[H(<id>:1)."
        case rewritten = "\u{1b}[H(<id>:2)."

        func update(_ id: String) -> String { rawValue.replacingOccurrences(of: "<id>", with: id) }
        var established: Bool { self == .selected || self == .substituted }
        var expected: String? {
            switch self {
            case .selected: "Café 🐇\nretry later"
            case .timer: "retry later"
            default: nil
            }
        }
    }

    @Test(arguments: PendingCitation.allCases)
    func pendingCitationChecksTheSelectedRow(_ change: PendingCitation) async throws {
        let (fixture, session, view, reader, id) = try await SelectionFixture().shareSelection()
        let token = change.established ? "[\(id):1-2]" : "(\(id):2)."
        let status = change.established ? "Working 1" : "Time 1"
        try await session.presentUpdate("\u{1b}[2J\u{1b}[H\(token)\r\n\(status)")
        if change.established { view.selectOccurrence(token) }
        let origin = try session.captureSelection(ifEstablished: change.established)
        let current = change.established ? try view.citationButton() : nil
        let before = fixture.board.changeCount
        let button = try current ?? view.citationButton()
        session.receiveFrames(change.update(id), "\u{1b}[?25l")
        if let origin {
            try #require(view.displayedRevision != session.liveRevision && !origin.isCurrent)
            try #require(
                view.accessibilitySelectedText() == token && button.title == "Show lines 1–2")
        } else {
            view.selectOccurrence(token)
            try #require(
                view.displayedRevision != session.liveRevision && button.title == "Show line 2")
        }
        try #require(button.accessibilityPerformPress() == (change.expected != nil))
        try await verifyPendingPress(change, reader, session)
        if let origin { #expect(!origin.reveal()) }
        #expect(
            fixture.board.changeCount == before && fixture.app.delegate.readers.drafts == [reader])
    }

    private func verifyPendingPress(
        _ change: PendingCitation, _ reader: TerminalReading, _ session: PrismSession
    ) async throws {
        let view = session.terminal
        func checkResult() throws {
            if let expected = change.expected {
                try #require(view.window?.firstResponder === reader.textView)
                try #require(reader.textView.accessibilitySelectedText() == expected)
            } else {
                try #require(!reader.hasTextSelection && view.window?.firstResponder === view)
            }
            try #require(session.process.sendCount == 0)
        }
        try checkResult()
        if change.established {
            try await waitFor("spinner redraw") { view.displayedRevision == session.liveRevision }
        }
        await drainTerminalCallbacks()
        try checkResult()
    }
}

extension TerminalWindowTests {
    @Test(arguments: [false, true], [false, true])
    func pendingRangeChecksBothPrintedRows(soft: Bool, rewritten: Bool) async throws {
        let (fixture, session, view, reader, id) = try await SelectionFixture().shareSelection()
        let prefix = "\(id):1-"
        let pad = soft ? String(repeating: " ", count: view.columns - prefix.count) : ""
        let printed = prefix + (soft ? "2" : "\r\n  2")
        let text = "\u{1b}[H\u{1b}[2Jheader\r\n\(pad)\(printed)\r\nTimer 1"
        try await session.presentUpdate(text)
        let token = prefix + (soft ? "\n2" : "\n  2")
        let range = (view.string as NSString).range(of: token)
        try #require(range.location != NSNotFound)
        let update = rewritten ? "\u{1b}[3;\(soft ? 1 : 3)H2" : "\rTimer 2"
        session.receiveFrames(update)
        view.setSelectedRange(range)
        try #require(view.accessibilitySelectedText() == (soft ? printed : token))
        try checkPendingRange(in: view, reader: reader, rewritten: rewritten)
        await drainTerminalCallbacks()
        try #require(
            session.process.sendCount == 0 && fixture.app.delegate.readers.drafts == [reader])
    }

    private func checkPendingRange(
        in view: PrismTerminalView, reader: TerminalReading, rewritten: Bool
    ) throws {
        let button = try view.citationButton()
        try #require(button.title == "Show lines 1–2")
        try #require(button.accessibilityPerformPress() == !rewritten)
        if rewritten {
            #expect(view.window?.firstResponder === view && !reader.hasTextSelection)
        } else {
            #expect(view.window?.firstResponder === reader.textView)
            #expect(reader.textView.accessibilitySelectedText() == "Café 🐇\nretry later")
        }
    }
}
