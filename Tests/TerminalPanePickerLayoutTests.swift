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
        let cell = TerminalPanePickerCell(choice)
        let host = try AppKitHost(cell, size: NSSize(width: 520, height: 46))
        defer { host.close() }
        try host.resize(to: NSSize(width: width, height: 46))
        for text in ["Right pane", "Result Ready", "Dialog open"] {
            let layout = try host.byRole(.staticText, name: text).exactlyOne().geometry
            let requiredWidth = try #require(pickerLabelWidth(text, in: cell))
            #expect(layout.frame.width >= requiredWidth - 1, "\(text)")
            #expect(layout.visibleRect == layout.frame, "\(text)")
        }
        let path = try host.byRole(.staticText, name: folder).exactlyOne().geometry
        let fullWidth = try #require(pickerLabelWidth(folder, in: cell))
        #expect(path.frame.width > 0 && path.frame.width < fullWidth)
    }

    // A clipped label can have the same frame at every window size.
    private func pickerLabelWidth(_ text: String, in view: NSView) -> CGFloat? {
        if let label = view as? NSTextField, label.stringValue == text {
            return label.intrinsicContentSize.width
        }
        return view.subviews.lazy.compactMap { pickerLabelWidth(text, in: $0) }.first
    }
}
