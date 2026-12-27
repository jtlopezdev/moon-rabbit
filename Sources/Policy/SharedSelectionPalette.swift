// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

/// Opaque sRGB surfaces keep the draft independent of program-supplied pane colors.
struct SharedSelectionPalette {
    typealias Ink = TerminalThemePalette.Ink

    let panel: Ink
    let rule: Ink
    let muted: Ink
    let highlight: Ink
    let review: Ink
    let insert: Ink
    static let buttonText: Ink = (light: 0xffffff, dark: 0x171429)

    init(_ theme: TerminalThemePalette) {
        let paper = theme.background
        let ink = theme.foreground
        panel = (
            Self.mix(paper.light, 0xffffff, 0.62),
            Self.mix(paper.dark, ink.dark, 0.045)
        )
        rule = Self.blend(panel, ink, 0.25)
        // Leave headroom for antialiased placeholder and footer text on light panels.
        muted = (Self.mix(ink.light, panel.light, 0.15), Self.mix(ink.dark, panel.dark, 0.20))
        // Deepen the day colors for white lettering. Keep the original night inks.
        review = (Self.mix(theme.attention.light, 0, 0.14), theme.attention.dark)
        insert = (Self.mix(theme.accent.light, 0, 0.14), theme.accent.dark)
        highlight = Self.blend(paper, review, 0.15)
    }

    private static func blend(_ base: Ink, _ tint: Ink, _ amount: Double) -> Ink {
        (mix(base.light, tint.light, amount), mix(base.dark, tint.dark, amount))
    }

    private static func mix(_ base: UInt32, _ tint: UInt32, _ amount: Double) -> UInt32 {
        func channel(_ shift: Int) -> UInt32 {
            let start = Double((base >> shift) & 255)
            let end = Double((tint >> shift) & 255)
            return UInt32((start + (end - start) * amount).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }
}
