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
