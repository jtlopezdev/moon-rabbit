// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import Testing

@testable import MoonPrism

@Test func liveRenditionRemembersIndependentFlagsAndBothColors() {
    var style = LiveStyle()
    style.apply([1, 3, 4, 7, 8, 35, 43])
    #expect(style.bold && style.italic && style.underline && style.inverse && style.concealed)
    #expect(style.foreground == .indexed(5))
    #expect(style.background == .indexed(3))
    style.apply([22, 23, 24, 27, 28, 97, 100])
    #expect(!style.bold && !style.italic && !style.underline)
    #expect(!style.inverse && !style.concealed)
    #expect(style.foreground == .indexed(15))
    #expect(style.background == .indexed(8))
    style.apply([39, 49])
    #expect(style == LiveStyle())
}

@Test func liveRenditionConsumesColorComponentsWithoutApplyingThemAsFlags() {
    var style = LiveStyle()
    style.apply([38, 5, 255, 48, 2, 1, 4, 8, 99_999])
    #expect(style.foreground == .indexed(255))
    #expect(style.background == .rgb(1, 4, 8))
    #expect(!style.bold && !style.underline && !style.concealed)
    let old = style
    for invalid in [[38], [48, 2, 0, 1], [48, 5], [38, 5, 256], [38, 2, 1, 256, 0], [38, 9]] {
        style.apply(invalid)
        #expect(style == old)
    }
    style.apply([0, 38, 2, 255, 0, 7, 48, 5, 15])
    #expect(style.foreground == .rgb(255, 0, 7))
    #expect(style.background == .indexed(15))
    style.apply([])
    #expect(style == LiveStyle())
}

@Test func liveGlyphsUseWholeClustersForWidthAndJoining() {
    for text in ["", "\u{0301}", "\u{200d}", "\u{fe0f}", "\u{000a}"] {
        #expect(LiveGlyph.width(text) == 0)
    }
    for text in ["q", " ", "0", "é", "e\u{0301}", "λ", "⌘", "☃", "☀︎", "·"] {
        #expect(LiveGlyph.width(text) == 1)
    }
    for text in ["컴", "界", "𠀀", "Ａ", "カ", "🔥", "🇯🇵", "👨‍👨‍👧", "🏄🏽", "1️⃣", "☀️", "☝🏽"] {
        #expect(LiveGlyph.width(text) == 2)
        var prefix = ""
        for scalar in text.unicodeScalars {
            #expect(LiveGlyph.joins(scalar, to: prefix) == !prefix.isEmpty)
            prefix.unicodeScalars.append(scalar)
        }
    }
    #expect(LiveGlyph.joins("\u{0301}", to: "e"))
    #expect(!LiveGlyph.joins("x", to: "e"))
    #expect(!LiveGlyph.joins("🇵", to: "🇯🇵"))
    let capped = "a" + String(repeating: "\u{0301}", count: 63)
    #expect(!LiveGlyph.joins("\u{0301}", to: capped))
}

@Test func unsupportedUnderlineColorsConsumeTheirOwnComponents() {
    var expected = LiveStyle()
    expected.apply([31, 4, 3])
    var observed = LiveStyle()
    observed.apply([31, 4, 58, 2, 1, 7, 8, 3])
    #expect(observed == expected)
    observed.apply([58, 5, 0])
    #expect(observed == expected)
    #expect(
        LiveToken.command(Array("58:2::1:7:8;58:5:0;3".utf8), final: 109)
            == .csi(prefix: nil, parameters: [58, 2, 1, 7, 8, 58, 5, 0, 3], final: 109))
}
