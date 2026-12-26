// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// Checking uses the excerpt and its footer. Only an editor needs room for
/// destination controls, the question and the primary action.
struct DraftPaneLayout {
    enum Mode {
        case editing, checking, collapsed

        var barHeight: CGFloat { self == .checking ? 0 : DraftPaneLayout.bar }

        func preferredHeight(multiple: Bool) -> CGFloat {
            switch self {
            case .editing: 306 + (multiple ? 24 : 0)
            case .checking: 152
            case .collapsed: DraftPaneLayout.bar
            }
        }
    }

    static let bar: CGFloat = 40
    static let previewHeight: CGFloat = 168
    let height: CGFloat
    let document: CGSize
    let showsTerminal: Bool

    init(size: CGSize, mode: Mode, preview: Bool, find: Bool, multiple: Bool = false) {
        let extra: CGFloat = (preview ? Self.previewHeight : 0) + (find ? 32 : 0)
        let preferred = mode.preferredHeight(multiple: multiple) + (mode == .collapsed ? 0 : extra)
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
