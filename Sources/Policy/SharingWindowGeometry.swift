// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Prefer room beside the current grid. A full-screen window keeps its frame.
struct SharingWindowGeometry {
    static let width: CGFloat = 388
    static let header: CGFloat = 40
    static let minimumHeight: CGFloat = 450

    let original: CGRect
    let expanded: CGRect
    let minimum: CGSize

    init(frame: CGRect, minimumSize: CGSize, chromeHeight: CGFloat, available: CGRect?) {
        original = frame
        minimum = CGSize(
            width: minimumSize.width + Self.width,
            height: max(minimumSize.height, Self.minimumHeight + chromeHeight))
        guard let available else {
            expanded = frame
            return
        }
        let width = min(available.width, frame.width + Self.width)
        let height = min(available.height, max(minimum.height, frame.height + Self.header))
        expanded = CGRect(
            x: max(available.minX, min(frame.minX, available.maxX - width)),
            y: max(available.minY, min(frame.maxY - height, available.maxY - height)),
            width: width, height: height)
    }

    func withoutSidebar(_ frame: CGRect) -> CGRect {
        frame == expanded ? original : frame
    }
}
