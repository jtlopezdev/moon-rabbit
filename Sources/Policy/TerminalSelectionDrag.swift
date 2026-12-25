// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

/// A later drag event or a return to the old spelling cannot restore a
/// selection whose source changed during this press.
enum TerminalSelectionDrag {
    case idle, tracking, cancelled

    func invalidated(if changed: Bool) -> Self {
        changed && self == .tracking ? .cancelled : self
    }
}
