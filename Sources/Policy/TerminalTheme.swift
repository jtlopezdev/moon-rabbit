// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct TerminalTheme: RawRepresentable, CaseIterable, Equatable {
    let rawValue: String
    let title: String
    let palette: TerminalThemePalette
    let needsInputPixels: TerminalBadgePixels
    let resultReadyPixels: TerminalBadgePixels

    static let moonRabbit = Self(
        "moonRabbit", "Moon Rabbit",
        badges: (NeedsInputPixels.moonRabbit, ResultReadyPixels.moonRabbit),
        palette: .init(
            foreground: (light: 0x403555, dark: 0xf4eafa),
            background: (light: 0xf6f0fa, dark: 0x23263f),
            attention: (light: 0xa34370, dark: 0xf4aac9),
            accent: (light: 0x92652a, dark: 0xebc987)))

    static let mercuryMist = Self(
        "mercuryMist", "Mercury Mist",
        badges: (NeedsInputPixels.mercuryMist, ResultReadyPixels.mercuryMist),
        palette: .init(
            foreground: (light: 0x203e54, dark: 0xdef4f6),
            background: (light: 0xeaf6f8, dark: 0x172c40),
            attention: (light: 0x4357a0, dark: 0xadbcff),
            accent: (light: 0x185f75, dark: 0x80dce5)))

    static let marsAfterglow = Self(
        "marsAfterglow", "Mars Afterglow",
        badges: (NeedsInputPixels.marsAfterglow, ResultReadyPixels.marsAfterglow),
        palette: .init(
            foreground: (light: 0x512e42, dark: 0xffe5da),
            background: (light: 0xfff0ed, dark: 0x352336),
            attention: (light: 0x75406c, dark: 0xd9a4df),
            accent: (light: 0xa13c45, dark: 0xff9d89)))

    static let jupiterClover = Self(
        "jupiterClover", "Jupiter Clover",
        badges: (NeedsInputPixels.jupiterClover, ResultReadyPixels.jupiterClover),
        palette: .init(
            foreground: (light: 0x244138, dark: 0xe4f1dd),
            background: (light: 0xeff7ee, dark: 0x1e302e),
            attention: (light: 0x945572, dark: 0xefadc4),
            accent: (light: 0x386c4c, dark: 0xacd8a2)))

    static let venusRibbon = Self(
        "venusRibbon", "Venus Ribbon",
        badges: (NeedsInputPixels.venusRibbon, ResultReadyPixels.venusRibbon),
        palette: .init(
            foreground: (light: 0x4e3731, dark: 0xffedcd),
            background: (light: 0xfff2df, dark: 0x292942),
            attention: (light: 0x3a5e9b, dark: 0x9ec9ff),
            accent: (light: 0x9a5123, dark: 0xffbc7b)))

    static let allCases = [moonRabbit, mercuryMist, marsAfterglow, jupiterClover, venusRibbon]

    private init(
        _ rawValue: String, _ title: String,
        badges: (needsInput: TerminalBadgePixels, resultReady: TerminalBadgePixels),
        palette: TerminalThemePalette
    ) {
        self.rawValue = rawValue
        self.title = title
        self.palette = palette
        needsInputPixels = badges.needsInput
        resultReadyPixels = badges.resultReady
    }

    init?(rawValue: String) {
        guard let theme = Self.allCases.first(where: { $0.rawValue == rawValue }) else {
            return nil
        }
        self = theme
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
    let attention: Ink
    let accent: Ink
}
