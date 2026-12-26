// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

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
            if string.contains("Fixture accepted Stop.") { break }
            try await advanceTranscript(-4)
        }
        try #require(string.contains("Fixture accepted Stop.") && string.contains(answer))
        try #require(!smokeSession.isScrolledBack)
    }

    private func advanceTranscript(_ delta: Int32) async throws {
        let before = firstParagraph
        try turnWheel(delta)
        try await waitFor("the client's transcript to move") {
            self.firstParagraph != before
        }
    }

    private var firstParagraph: String {
        let rows = string.components(separatedBy: "\n")
        guard let index = rows.firstIndex(where: { $0.contains("Paragraph ") }) else { return "" }
        return "\(index):\(rows[index])"
    }

    func turnWheel(_ delta: Int32) throws {
        let wheel = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: delta, wheel2: 0,
                wheel3: 0))
        if let window, let screen = NSScreen.screens.first {
            let local = NSPoint(x: bounds.midX, y: bounds.midY)
            let point = window.convertPoint(toScreen: convert(local, to: nil))
            wheel.location = CGPoint(x: point.x, y: screen.frame.maxY - point.y)
        }
        scrollWheel(with: try #require(NSEvent(cgEvent: wheel)))
    }
}
