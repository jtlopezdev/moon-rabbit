// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// A physical column. Empty text distinguishes unwritten cells from printed
/// spaces. Width zero marks the second column of a wide grapheme.
public struct LiveCell: Sendable, Equatable {
    // Rejoining wrapped rows copies cells by value. With the style first,
    // Swift can handle the optional link before retaining the text, keeping
    // the same array stride with fewer registers live across the retains.
    public internal(set) var style: LiveStyle
    // Zero for a continuation, one or two for a glyph. This fits alongside
    // the style flags without a machine word in every screen and history cell.
    private var columns: UInt8
    public internal(set) var text: String
    public internal(set) var width: Int {
        get { Int(columns) }
        set { columns = UInt8(newValue) }
    }

    init(text: String = "", width: Int = 1, style: LiveStyle = LiveStyle()) {
        self.text = text
        columns = UInt8(width)
        self.style = style
    }
}
