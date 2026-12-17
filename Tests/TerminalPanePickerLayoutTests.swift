// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [CGFloat(280), 296, 336])
    func longPickerLabelsLeaveRoomForSplitPositionAndStatus(width: CGFloat) throws {
        let folder = "~/" + String(repeating: "worktree/", count: 28) + "repository"
        let choice = TerminalPaneChoice(
            id: UUID(), title: String(repeating: "Long title ", count: 20), folder: folder,
            position: "Right pane", status: .resultReady, canReveal: false)
        let host = try AppKitHost(
            TerminalPanePickerCell(choice), size: NSSize(width: 520, height: 46))
        defer { host.close() }
        try host.resize(to: NSSize(width: width, height: 46))

        let compressed = [choice.title, folder]
        let labels = compressed + ["Right pane", "Result Ready", "Dialog open"]
        for (index, text) in labels.enumerated() {
            let label = try host.staticText(text)
            #expect(label.atLookup.value == text)
            try expectPickerLayout(label, compressed: compressed.contains(text), text: text)
            for other in labels.dropFirst(index + 1) {
                #expect(try !label.overlaps(host.staticText(other)), "\(text) and \(other)")
            }
        }
    }

    private func expectPickerLayout(_ label: Element, compressed: Bool, text: String) throws {
        let layout = try label.textLayout
        if compressed {
            #expect(!layout.frame.isEmpty, "\(text)")
            #expect(layout.frame.width < layout.intrinsicWidth, "\(text)")
            #expect(!layout.isClippedByAncestors, "\(text)")
            #expect(!layout.fits, "\(text)")
        } else {
            #expect(layout.intrinsicWidth > 0, "\(text)")
            #expect(layout.frame.width >= layout.intrinsicWidth - 1, "\(text)")
            #expect(layout.isFullyVisible, "\(text)")
        }
    }
}
