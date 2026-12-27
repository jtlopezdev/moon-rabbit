// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismEvidenceRevealsTheOriginalDisjointRanges() async throws {
        let probe = ShellProbe(makeSession: startupSession)
        defer { probe.session.close() }
        let session = try #require(probe.session as? PrismSession)
        let view = session.terminal
        session.launch(shellFixture(#"printf 'a🐇--a🐇\033[8msecret\033[m'"#))
        try await probe.waitForEnd()
        #expect(session.selectionEvidence() == nil)
        let original = [
            NSValue(range: NSRange(location: 5, length: 3)),
            NSValue(range: NSRange(location: 9, length: 5)),
        ]
        view.selectedRanges = original
        let captured = session.captureReading(.selection, byteLimit: 32)
        let evidence = try #require(session.selectionEvidence())
        #expect(captured == .retained("a🐇\n     "))
        view.setSelectedRange(NSRange(location: 0, length: 3))
        #expect(evidence.isCurrent)
        #expect(evidence.reveal())
        #expect(view.selectedRanges == original)
        #expect(session.captureReading(.selection, byteLimit: 32) == captured)
    }

    @Test
    func prismEvidenceExpiresBeforeAndAfterAnIdenticalRepaint() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let view = session.terminal
        session.launch(
            shellFixture(
                #"""
                /bin/stty -echo || exit 1
                printf 'same'
                IFS= read -r line && [ "$line" = go ] || exit 2
                printf '\rsame'
                IFS= read -r finish
                """#))
        try await waitFor("first observation") { view.string.hasPrefix("same") }
        view.setSelectedRange(NSRange(location: 0, length: 4))
        let evidence = try #require(session.selectionEvidence())
        let other = NSRange(location: 2, length: 1)
        view.setSelectedRange(other)
        try #require(session.send(Array("go\r".utf8)))
        try whileHoldingMainActor("the redraw to reach Moon Prism") { !evidence.isCurrent }
        #expect(session.selectionEvidence() == nil)
        #expect(!evidence.reveal() && view.selectedRange() == other)
        try await waitFor("a fresh presentation") { session.selectionEvidence() != nil }
        #expect(view.string.hasPrefix("same") && session.isRunning)
        #expect(!evidence.reveal() && view.selectedRange() == other)
    }

    @Test
    func prismEvidenceStaysExpiredAfterScrollAndResizeRoundTrips() async throws {
        let probe = ShellProbe(makeSession: startupSession)
        defer { probe.session.close() }
        let session = try #require(probe.session as? PrismSession)
        let view = session.terminal
        let size = view.frame.size
        let rows = String(repeating: "row\n", count: view.rows + 10)
        session.launch(shellFixture("printf '\(rows)'"))
        try await probe.waitForEnd()
        view.setSelectedRange(NSRange(location: 0, length: 3))
        let first = try #require(session.selectionEvidence())
        session.scroll(by: 1)
        session.scroll(by: -1)
        view.setSelectedRange(NSRange(location: 0, length: 3))
        let second = try #require(session.selectionEvidence())
        #expect(!first.reveal() && second.isCurrent)
        view.setFrameSize(NSSize(width: size.width + 100, height: size.height))
        view.setFrameSize(size)
        #expect(!second.reveal())
    }

    @Test
    func prismEvidenceDoesNotRetainAClosedSource() async throws {
        weak var original: PrismSession?
        let evidence: TerminalSelectionEvidence
        do {
            let probe = ShellProbe(makeSession: startupSession)
            let session = try #require(probe.session as? PrismSession)
            original = session
            defer { session.close() }
            session.launch(shellFixture("printf source"))
            try await probe.waitForEnd()
            session.terminal.selectAll(nil)
            evidence = try #require(session.selectionEvidence())
            session.close()
            #expect(session.selectionEvidence() == nil)
            #expect(!evidence.reveal())
        }
        try await waitFor("source release") { original == nil }
        #expect(!evidence.isCurrent)
    }

    @Test
    func prismEvidenceChecksThePresentationAgainAfterSelectionCallbacks() {
        var current = true
        let evidence = TerminalSelectionEvidence(
            current: { current },
            restore: {
                current = false
                return true
            })
        #expect(!evidence.reveal())
    }
}
