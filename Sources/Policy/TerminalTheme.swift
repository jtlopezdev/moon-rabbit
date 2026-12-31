// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

enum TerminalTheme: String, CaseIterable {
    case moonRabbit, mercuryMist, marsAfterglow, jupiterClover, venusRibbon

    var title: String {
        switch self {
        case .moonRabbit: "Moon Rabbit"
        case .mercuryMist: "Mercury Mist"
        case .marsAfterglow: "Mars Afterglow"
        case .jupiterClover: "Jupiter Clover"
        case .venusRibbon: "Venus Ribbon"
        }
    }

    var palette: TerminalThemePalette {
        switch self {
        case .moonRabbit:
            .init(
                foreground: (light: 0x412d55, dark: 0xf7e8fa),
                background: (light: 0xf9edf6, dark: 0x201d3b),
                action: (light: 0x6b419c, dark: 0xd5b9ff),
                attention: (light: 0xa83268, dark: 0xff99bc),
                accent: (light: 0x895611, dark: 0xffd47d))
        case .mercuryMist:
            .init(
                foreground: (light: 0x203e54, dark: 0xdef4f6),
                background: (light: 0xeaf6f8, dark: 0x172c40),
                action: (light: 0x215585, dark: 0x98d2ff),
                attention: (light: 0x4357a0, dark: 0xadbcff),
                accent: (light: 0x185f75, dark: 0x80dce5))
        case .marsAfterglow:
            .init(
                foreground: (light: 0x512e42, dark: 0xffe5da),
                background: (light: 0xfff0ed, dark: 0x352336),
                action: (light: 0x8c315a, dark: 0xffb4ce),
                attention: (light: 0x75406c, dark: 0xd9a4df),
                accent: (light: 0xa13c45, dark: 0xff9d89))
        case .jupiterClover:
            .init(
                foreground: (light: 0x244138, dark: 0xe4f1dd),
                background: (light: 0xeff7ee, dark: 0x1e302e),
                action: (light: 0x236052, dark: 0x91dfc2),
                attention: (light: 0x945572, dark: 0xefadc4),
                accent: (light: 0x386c4c, dark: 0xacd8a2))
        case .venusRibbon:
            .init(
                foreground: (light: 0x4e3731, dark: 0xffedcd),
                background: (light: 0xfff2df, dark: 0x292942),
                action: (light: 0x884333, dark: 0xffb6a1),
                attention: (light: 0x3a5e9b, dark: 0x9ec9ff),
                accent: (light: 0x9a5123, dark: 0xffbc7b))
        }
    }

    static func saved(_ rawValue: String?) -> Self {
        rawValue.flatMap(Self.init(rawValue:)) ?? .moonRabbit
    }

    static func legacySelection(hasSelection: Bool, rawValue: String?) -> Self? {
        guard !hasSelection else { return nil }
        return rawValue.flatMap(Self.init(rawValue:))
    }
}

struct TerminalThemePalette {
    typealias Ink = (light: UInt32, dark: UInt32)

    let foreground: Ink
    let background: Ink
    let action: Ink
    let attention: Ink
    let accent: Ink
}
