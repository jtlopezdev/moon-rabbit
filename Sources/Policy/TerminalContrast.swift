// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

struct TerminalContrast {
    static let textMinimum = 4.5
    static let nonTextMinimum = 3.0

    let red: Double
    let green: Double
    let blue: Double
}

extension TerminalContrast {
    init(_ rgb: UInt32) {
        self.init(
            red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255)
    }

    private var luminance: Double {
        0.2126 * Self.linear(red) + 0.7152 * Self.linear(green)
            + 0.0722 * Self.linear(blue)
    }

    func ratio(against other: Self) -> Double {
        let first = luminance
        let second = other.luminance
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    fileprivate var eightBit: Self {
        func rounded(_ channel: Double) -> Double { (channel * 255).rounded() / 255 }
        return Self(red: rounded(red), green: rounded(green), blue: rounded(blue))
    }

    private static func linear(_ component: Double) -> Double {
        component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
    }
}

extension TerminalThemePalette {
    func indicatorColors(dark: Bool, against backing: TerminalContrast) -> (
        fill: UInt32, text: UInt32
    ) {
        let fill = indicatorFill(dark: dark, against: backing)
        return (fill, contrastingBackground(against: TerminalContrast(fill)))
    }

    private func indicatorFill(dark: Bool, against backing: TerminalContrast) -> UInt32 {
        let preferred = dark ? accent.dark : accent.light
        let ink = TerminalContrast(preferred)
        // OSC 11 can supply 16-bit channels. An 8-bit backing can cross the cutoff.
        let minimum = min(ink.ratio(against: backing), ink.ratio(against: backing.eightBit))
        if minimum >= TerminalContrast.nonTextMinimum {
            return preferred
        }
        // Every theme's background pair spans at least 9:1, so one ink reaches 3:1.
        return contrastingBackground(against: backing)
    }

    private func contrastingBackground(against backing: TerminalContrast) -> UInt32 {
        let lightRatio = TerminalContrast(background.light).ratio(against: backing)
        let darkRatio = TerminalContrast(background.dark).ratio(against: backing)
        return lightRatio > darkRatio ? background.light : background.dark
    }
}
