// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

extension PrismTerminalView {
    func verifyCodexScroll(in controller: TerminalWindowController) async throws {
        let link = (self.string as NSString).range(of: "https://example.org/page")
        try #require(link.location != NSNotFound)
        #expect(
            self.smokeSession.links.link(at: link.location)
                == URL(string: "https://example.org/page").map(PrismLink.visible))
        let first = try #require((0..<60).first { self.string.contains("Paragraph \($0).") })
        try #require(first > 0)
        let earlier = "Paragraph \(first - 1)."
        try self.turnWheel(4)
        try await waitForAgentSmoke("an earlier Codex paragraph", in: controller) {
            self.string.contains(earlier)
        }
        #expect(!self.smokeSession.isScrolledBack)
        try self.turnWheel(-4)
        try await waitFor("the latest Codex response") {
            self.string.contains("Fixture accepted Stop.") && !self.string.contains(earlier)
        }
        if ProcessInfo.processInfo.environment["MOON_RABBIT_KEEP_EVIDENCE"] == "1" {
            try await recoverCodexEvidence()
        }
    }

    /// Optional comparison against Check in the same client and transcript.
    /// Count delivered wheel events, not human gestures or task duration.
    private func recoverCodexEvidence() async throws {
        let answer = "Retry later (MR"
        try #require(string.contains(answer))
        var steps = 0
        while !string.contains("2 | retry later") && steps < 48 {
            try await advanceTranscript(4)
            steps += 1
        }
        try #require(string.contains("2 | retry later"))
        print("CODEX_EVIDENCE steps=\(steps) answerVisible=\(string.contains(answer))")
        try #require(!smokeSession.isScrolledBack)
        for _ in 0...steps {
            if string.contains("Can you share the timeout line?") { break }
            try await advanceTranscript(-4)
        }
        try #require(string.contains("Can you share the timeout line?") && string.contains(answer))
        try #require(!smokeSession.isScrolledBack)
    }

    private func advanceTranscript(_ delta: Int32) async throws {
        let before = firstParagraph
        try turnWheel(delta)
        try await eventually(self.firstParagraph != before)
    }

    private var firstParagraph: String {
        let rows = string.components(separatedBy: "\n")
        guard let index = rows.firstIndex(where: { $0.contains("Paragraph ") }) else { return "" }
        return "\(index):\(rows[index])"
    }

    func turnWheel(_ delta: Int32) throws {
        let wheel = try prismWheel(.line, delta)
        if let window, let screen = NSScreen.screens.first {
            let local = NSPoint(x: bounds.midX, y: bounds.midY)
            let point = window.convertPoint(toScreen: convert(local, to: nil))
            wheel.location = CGPoint(x: point.x, y: screen.frame.maxY - point.y)
        }
        scrollWheel(with: try #require(NSEvent(cgEvent: wheel)))
    }
}

func prismWheel(
    _ units: CGScrollEventUnit, _ delta: Int32, sourceLocation: SourceLocation = #_sourceLocation
) throws -> CGEvent {
    try #require(
        CGEvent(
            scrollWheelEvent2Source: nil, units: units, wheelCount: 1,
            wheel1: delta, wheel2: 0, wheel3: 0), sourceLocation: sourceLocation)
}

extension PrismTerminalView {
    /// Compare the same printed line in the pinned client's transcript with
    /// Check. Only the synthetic smoke fixture reads the scripted reply.
    func compareCodexTranscript(in app: AppFixture, project: CodexProject) async throws {
        let wanted = "2 | retry later"
        let answer = "Can you share the timeout line?"
        let events = try project.events
        let drafts = app.delegate.readers.drafts
        try #require(string.contains(answer) && !string.contains(wanted))
        project.writes.begin(smokeSession)
        defer { project.writes.finish() }
        try app.type("\u{14}", keyCode: UInt16(kVK_ANSI_T), in: self, modifiers: [.control])
        var pages = 0
        while !string.contains(wanted) && pages < 12 {
            let old = firstParagraph
            try app.type("\u{f72c}", keyCode: UInt16(kVK_PageUp), in: self, modifiers: [.function])
            try await waitFor("the previous transcript page") { self.firstParagraph != old }
            pages += 1
        }
        try #require(string.contains(wanted) && !smokeSession.isScrolledBack)
        print("CODEX_TRANSCRIPT pages=\(pages) answerVisible=\(string.contains(answer))")
        try await keepAndReturn(in: app, wanted: wanted, answer: answer)
        let expected = "\u{14}" + String(repeating: "\u{1b}[5~", count: pages) + "\u{14}"
        try #require(project.writes.input.flatMap { $0 } == Array(expected.utf8))
        try #require(try project.events == events && app.delegate.readers.drafts == drafts)
    }

    private func keepAndReturn(in app: AppFixture, wanted: String, answer: String) async throws {
        let host = try #require(window)
        let previous = app.delegate.windowSelection
        app.delegate.selectWindow(host)
        defer { app.delegate.windowSelection = previous }
        try app.press("K", keyCode: UInt16(kVK_ANSI_K), in: host, modifiers: [.command, .shift])
        let kept = try #require(app.delegate.readers.windows.last)
        defer { kept.close() }
        let range = try kept.choosePassage(wanted)
        try #require(host.makeFirstResponder(self))
        try app.type("\u{14}", keyCode: UInt16(kVK_ANSI_T), in: self, modifiers: [.control])
        try await waitFor("return from the client's transcript") { self.string.contains(answer) }
        let text = kept.reading.textView
        try #require(!string.contains(wanted) && text.selectedRange() == range)
        try #require(text.accessibilitySelectedText() == wanted && host.firstResponder === self)
    }
}
