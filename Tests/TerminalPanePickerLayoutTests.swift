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
        let initial = NSSize(width: 520, height: 46)
        let host = try AppKitHost(TerminalPanePickerCell(choice), size: initial)
        defer { host.close() }
        try #require(try host.contentSize == initial)
        try host.resize(to: NSSize(width: width, height: 46))

        let compressed = [choice.title, folder]
        let labels = compressed + ["Right pane", "Result Ready", "Dialog open"]
        for (index, text) in labels.enumerated() {
            let label = try host.staticText(text)
            #expect(label.atLookup.value == text)
            try expectPickerLayout(label, compressed: compressed.contains(text))
            for other in labels.dropFirst(index + 1) {
                #expect(try !label.overlaps(host.staticText(other)), "\(text) and \(other)")
            }
        }
    }

    private func expectPickerLayout(_ label: Element, compressed: Bool) throws {
        let layout = try label.textLayout
        let detail: Comment = "\(label.atLookup.name ?? "Picker label") \(layout)"
        let width = layout.availableSize.width
        #expect(layout.frame.size == layout.availableSize, detail)
        if compressed {
            #expect(!layout.frame.isEmpty, detail)
            #expect(width < layout.intrinsicWidth, detail)
            #expect(layout.availableSize.height >= layout.requiredHeight, detail)
            #expect(!layout.isClippedByAncestors, detail)
            #expect(layout.fitEstimate == .exceedsAvailableSpace, detail)
        } else {
            #expect(layout.intrinsicWidth > 0, detail)
            #expect(width >= layout.intrinsicWidth - 1, detail)
            #expect(layout.fitsWithoutClipping, detail)
        }
    }
}
