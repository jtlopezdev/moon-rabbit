// Copyright (c) 2027 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismViewPaint {
    // The margins have no characters for TextKit to style or select.
    // Draw over its background, then let the cursor and composition draw on top.
    func drawMargins(_ runs: [PrismBackgroundRun], in rect: NSRect) {
        for run in runs {
            let area = NSRect(
                x: CGFloat(run.columns.lowerBound) * cell.width, y: CGFloat(run.row) * cell.height,
                width: CGFloat(run.columns.count) * cell.width, height: cell.height)
            guard area.intersects(rect) else { continue }
            run.color.fill.setFill()
            area.fill()
        }
    }
}
