// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

struct TerminalContrast {
    static let textMinimum = 4.5
    static let nonTextMinimum = 3.0

    let red: Double
    let green: Double
    let blue: Double
    private let luminance: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
        luminance =
            0.2126 * Self.linear(red) + 0.7152 * Self.linear(green)
            + 0.0722 * Self.linear(blue)
    }

    init(_ rgb: UInt32) {
        self.init(
            red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255)
    }

    func ratio(against other: Self) -> Double {
        (max(luminance, other.luminance) + 0.05) / (min(luminance, other.luminance) + 0.05)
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
        let preferred = dark ? accent.dark : accent.light
        let ink = TerminalContrast(preferred)
        let light = TerminalContrast(background.light)
        let deep = TerminalContrast(background.dark)
        // Every theme's background pair spans at least 9:1, so one ink reaches 3:1.
        func contrasting(_ color: TerminalContrast) -> (rgb: UInt32, ink: TerminalContrast) {
            light.ratio(against: color) > deep.ratio(against: color)
                ? (background.light, light) : (background.dark, deep)
        }
        // OSC 11 can supply 16-bit channels. An 8-bit backing can cross the cutoff.
        let minimum = min(ink.ratio(against: backing), ink.ratio(against: backing.eightBit))
        let fill =
            minimum >= TerminalContrast.nonTextMinimum
            ? (rgb: preferred, ink: ink) : contrasting(backing)
        return (fill.rgb, contrasting(fill.ink).rgb)
    }
}
