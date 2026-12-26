// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// Checking uses the excerpt and its footer. Only an editor needs room for
/// destination controls, the question and the primary action.
struct DraftPaneLayout {
    enum Mode {
        case editing, checking, collapsed

        var barHeight: CGFloat { self == .checking ? 0 : DraftPaneLayout.bar }

        func preferredHeight(selection: (lines: Int, multiple: Bool)) -> CGFloat {
            switch self {
            case .editing: 306 + (selection.multiple ? 24 : 0)
            case .checking: selection.lines <= 2 ? 104 : 152
            case .collapsed: DraftPaneLayout.bar
            }
        }
    }

    static let bar: CGFloat = 40
    static let previewHeight: CGFloat = 168
    let height: CGFloat
    let document: CGSize
    let showsTerminal: Bool

    // Terminal text uses flipped coordinates. Put the evidence on the
    // opposite side of the reference without inspecting the reply.
    static func keepTop(reference: CGRect, in bounds: CGRect) -> Bool {
        !reference.isEmpty && reference.intersects(bounds) && reference.midY < bounds.midY
    }

    static func wholeRows(in height: CGFloat, cell: CGFloat) -> CGFloat {
        height - height.truncatingRemainder(dividingBy: cell)
    }

    init(
        size: CGSize, mode: Mode, preview: Bool, find: Bool,
        selection: (lines: Int, multiple: Bool) = (1, false)
    ) {
        let extra: CGFloat = (preview ? Self.previewHeight : 0) + (find ? 32 : 0)
        let preferred =
            mode.preferredHeight(selection: selection) + (mode == .collapsed ? 0 : extra)
        // Aim for five rows plus insets while drafting. A short split can
        // still show the response beside a line check in two or three rows.
        let minimum: CGFloat = mode == .checking ? 60 : 112
        showsTerminal = mode == .collapsed || size.height - preferred >= minimum
        if mode == .collapsed {
            height = min(Self.bar, max(0, size.height - 22))
        } else {
            height = showsTerminal ? preferred : size.height
        }
        document = CGSize(width: max(350, size.width), height: max(height, preferred))
    }
}

extension DraftPaneLayout {
    /// Only move two clipped edges. Prefer finishing the following paragraph
    /// and never displace a whole one to do so.
    static func readingTop(visible: CGRect, first: CGRect, last: CGRect) -> CGFloat? {
        guard first.minY < visible.minY, last.maxY > visible.maxY else { return nil }
        if last.maxY - first.maxY <= visible.height {
            return (first.maxY + last.maxY - visible.height) / 2
        }
        if last.minY - first.minY <= visible.height {
            return (first.minY + last.minY - visible.height) / 2
        }
        return nil
    }
}
