// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    func addPaneResizeItems(to menu: NSMenu) {
        for (title, action) in [("Grow Pane", PaneResize.grow), ("Shrink Pane", .shrink)] {
            let item = menu.addItem(
                withTitle: title, action: #selector(resizePane(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action
        }
    }

    func paneResizeTarget(for item: NSMenuItem) -> (window: TerminalWindow, position: CGFloat)? {
        guard let action = item.representedObject as? PaneResize,
            let controller = activeController, controller.canPerformPaneCommands,
            controller.canFocusOtherPane, let window = controller.terminalWindow,
            let position = window.resizePosition(
                for: action, primary: controller.terminalPanes.first === controller.activePane,
                minimumViewportSizes: controller.terminalPanes.map(\.session.minimumViewportSize))
        else { return nil }
        return (window, position)
    }

    @objc func resizePane(_ item: NSMenuItem) {
        guard let target = paneResizeTarget(for: item) else { return }
        target.window.setDividerPosition(target.position)
    }
}

extension TerminalSplitView {
    var direction: SplitDirection { isVertical ? .right : .below }

    var primaryExtent: CGFloat? {
        guard arrangedSubviews.count == 2, let first = arrangedSubviews.first else { return nil }
        return direction.extent(in: first.frame.size)
    }

    var geometry: SplitDividerGeometry {
        SplitDividerGeometry(direction: direction, size: bounds.size, thickness: dividerThickness)
    }

    func position(for target: SplitDividerGeometry.Target, minimumViewportSizes: [CGSize])
        -> CGFloat?
    {
        let extent = minimumViewportSizes.map(direction.extent(in:)).max() ?? 0
        return geometry.position(
            for: target, nativeMinimum: minPossiblePositionOfDivider(at: 0),
            nativeMaximum: maxPossiblePositionOfDivider(at: 0),
            minimumPaneExtent: TerminalPaneChrome.minimumPaneExtent(
                for: direction, viewportExtent: extent))
    }
}
