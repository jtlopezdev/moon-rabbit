// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

enum TerminalWorkspaceFrame {
    static func fit(
        _ frame: CGRect?, in visibleFrames: [CGRect], minimumSize: CGSize,
        nativeMinimumSize: CGSize = .zero
    ) -> CGRect? {
        let minimum = CGSize(
            width: max(minimumSize.width, nativeMinimumSize.width),
            height: max(minimumSize.height, nativeMinimumSize.height))
        guard let frame, isUsable(frame, minimumSize: minimumSize),
            let screen = visibleFrames.filter({ isUsable($0, minimumSize: minimum) }).max(by: {
                overlap(of: frame, with: $0) < overlap(of: frame, with: $1)
            })
        else { return nil }

        let width = min(max(frame.width, minimum.width), screen.width)
        let height = min(max(frame.height, minimum.height), screen.height)
        return CGRect(
            x: min(max(frame.minX, screen.minX), screen.maxX - width),
            y: min(max(frame.minY, screen.minY), screen.maxY - height),
            width: width, height: height)
    }

    private static func isUsable(_ frame: CGRect, minimumSize: CGSize) -> Bool {
        !frame.isInfinite && frame.size.width > 0 && frame.size.height > 0
            && frame.size.width >= minimumSize.width && frame.size.height >= minimumSize.height
            && [frame.minX, frame.minY, frame.maxX, frame.maxY].allSatisfy(\.isFinite)
    }

    private static func overlap(of frame: CGRect, with screen: CGRect) -> CGFloat {
        let overlap = frame.intersection(screen)
        return overlap.width * overlap.height
    }
}
