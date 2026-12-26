// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// Give review its own space above the live composer. A short split switches
/// surfaces in place. In a very narrow split the document scrolls horizontally.
struct DraftPaneLayout {
    static let bar: CGFloat = 40
    static let previewHeight: CGFloat = 168
    let height: CGFloat
    let document: CGSize
    let showsTerminal: Bool

    init(size: CGSize, expanded: Bool, preview: Bool, find: Bool) {
        let extra: CGFloat = (preview ? Self.previewHeight : 0) + (find ? 32 : 0)
        let preferred: CGFloat = expanded ? 402 + extra : Self.bar
        let remaining = size.height - preferred
        showsTerminal = !expanded || remaining >= 144
        if expanded {
            height = showsTerminal ? preferred : size.height
        } else {
            // Preserve space for a line even at the minimum split height.
            height = min(Self.bar, max(0, size.height - 22))
        }
        document = CGSize(width: max(350, size.width), height: max(height, preferred))
    }
}
