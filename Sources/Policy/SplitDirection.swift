// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

enum SplitDirection: String, Codable {
    case right
    case below

    var usesVerticalDivider: Bool { self == .right }

    func panePositionLabel(isPrimary: Bool) -> String {
        switch self {
        case .right: isPrimary ? "Left pane" : "Right pane"
        case .below: isPrimary ? "Top pane" : "Bottom pane"
        }
    }

    func centeredDivider(in size: CGSize, thickness: CGFloat) -> CGFloat {
        let extent = usesVerticalDivider ? size.width : size.height
        return max(0, extent - thickness) / 2
    }

    func accentEdge(in divider: CGRect, nextTo pane: CGRect) -> CGRectEdge {
        if usesVerticalDivider {
            return pane.midX < divider.midX ? .minXEdge : .maxXEdge
        }
        return pane.midY < divider.midY ? .minYEdge : .maxYEdge
    }
}
