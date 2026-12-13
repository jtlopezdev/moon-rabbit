// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [CGFloat(280), 296, 336])
    func longPickerLabelsLeaveRoomForSplitPositionAndStatus(width: CGFloat) throws {
        let folder = "~/" + String(repeating: "worktree/", count: 28) + "repository"
        let choice = TerminalPaneChoice(
            id: UUID(), title: String(repeating: "Long title ", count: 20), folder: folder,
            position: "Right pane", status: .resultReady, canReveal: false)
        let cell = TerminalPanePickerCell(choice)
        let bounds = CGRect(x: 0, y: 0, width: width, height: 46)
        cell.frame = bounds
        cell.layoutSubtreeIfNeeded()
        let stack = try #require(cell.subviews.first as? NSStackView)
        let labels = stack.arrangedSubviews.compactMap { $0 as? NSStackView }
            .flatMap(\.arrangedSubviews).compactMap { $0 as? NSTextField }
        for text in ["Right pane", "Result Ready", "Dialog open"] {
            let label = try #require(labels.first { $0.stringValue == text })
            #expect(label.frame.width >= label.intrinsicContentSize.width - 1)
            #expect(bounds.contains(label.convert(label.bounds, to: cell)))
        }
        let path = try #require(labels.first { $0.stringValue == folder })
        #expect(path.frame.width < path.intrinsicContentSize.width)
    }
}
