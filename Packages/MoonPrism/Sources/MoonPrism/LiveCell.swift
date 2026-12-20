// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// A physical column. Empty text distinguishes unwritten cells from printed
/// spaces. Width zero marks the second column of a wide grapheme.
public struct LiveCell: Sendable, Equatable {
    public internal(set) var text: String
    public internal(set) var width: Int
    public internal(set) var style: LiveStyle

    init(text: String = "", width: Int = 1, style: LiveStyle = LiveStyle()) {
        self.text = text
        self.width = width
        self.style = style
    }
}
