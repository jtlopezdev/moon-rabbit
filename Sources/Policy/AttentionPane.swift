// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct AttentionPane {
    let needsInput: Bool
    let canReveal: Bool

    private var canJump: Bool { needsInput && canReveal }

    static func next(in panes: [Self], active: Int?, activeHasKeyboardFocus: Bool) -> Int? {
        guard let active, panes.indices.contains(active) else {
            return panes.firstIndex(where: \.canJump)
        }
        // Find keeps the pane active. Include it last only when the terminal lacks focus.
        let wrapEnd = activeHasKeyboardFocus ? active : active + 1
        return panes[(active + 1)...].firstIndex(where: \.canJump)
            ?? panes[..<wrapEnd].firstIndex(where: \.canJump)
    }
}
