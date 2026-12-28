// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

enum PrismViewColor: Equatable {
    case indexed(UInt8)
    case rgb(UInt8, UInt8, UInt8)

    var color: TerminalContrast {
        switch self {
        case .indexed(let index): TerminalContrast(Self.palette(Int(index)))
        case .rgb(let red, let green, let blue):
            TerminalContrast(
                red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
        }
    }

    private static let ansi: [UInt32] = [
        0x000000, 0xcd0000, 0x00cd00, 0xcdcd00, 0x0000ee, 0xcd00cd, 0x00cdcd, 0xe5e5e5,
        0x7f7f7f, 0xff0000, 0x00ff00, 0xffff00, 0x5c5cff, 0xff00ff, 0x00ffff, 0xffffff,
    ]

    private static func palette(_ index: Int) -> UInt32 {
        if index < 16 { return ansi[index] }
        if index >= 232 { return UInt32(8 + (index - 232) * 10) * 0x010101 }
        let offset = index - 16
        let level: [UInt32] = [0, 95, 135, 175, 215, 255]
        return level[offset / 36] << 16 | level[(offset / 6) % 6] << 8 | level[offset % 6]
    }
}

struct PrismViewCell: Equatable {
    let text: String
    var width = 1
    var foreground: PrismViewColor?
    var background: PrismViewColor?
    var bold = false
    var italic = false
    var underline = false
    var inverse = false
    var hyperlink: String?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.width == rhs.width && lhs.sharesStyle(with: rhs)
            && lhs.text.utf8.elementsEqual(rhs.text.utf8)
    }

    // Keep the literal cell on its one-unit placeholder. AppKit otherwise
    // starts a new physical line before the rest of the terminal row.
    func displayText(attributes: inout [NSAttributedString.Key: Any]) -> String {
        if text.isEmpty { return String(repeating: " ", count: width) }
        switch text {
        case "\u{2028}", "\u{2029}":
            attributes[.terminalSeparator] = text
            return "�"
        default: return text
        }
    }

    func sharesStyle(with other: Self) -> Bool {
        foreground == other.foreground && background == other.background
            && bold == other.bold && italic == other.italic
            && underline == other.underline && inverse == other.inverse
            && (hyperlink ?? "").utf8.elementsEqual((other.hyperlink ?? "").utf8)
    }

    var hasInk: Bool {
        !text.isEmpty || background != nil || underline || inverse
    }
}

extension NSTextStorage {
    // Replacing the characters also moves TextKit's selection. Replaying a
    // saved range afterwards can discard a newer selection made by an observer.
    func applyPrismAttributes(from text: NSAttributedString) {
        beginEditing()
        defer { endEditing() }
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { style, range, _ in
            setAttributes(style, range: range)
        }
    }
}

extension TerminalContrast {
    fileprivate var prismColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }

    // Keep as much of the requested hue as possible while retaining readable text.
    fileprivate func readable(on backing: TerminalContrast) -> NSColor {
        if ratio(against: backing) >= 4.6 { return prismColor }
        let black = TerminalContrast(0)
        let white = TerminalContrast(0xffffff)
        let target =
            black.ratio(against: backing) > white.ratio(against: backing) ? black : white
        for level in 1...9 {
            func blend(_ channel: Double) -> Double {
                let value = channel + (target.red - channel) * Double(level) / 10
                return (value * 255).rounded() / 255
            }
            let adjusted = TerminalContrast(
                red: blend(red), green: blend(green), blue: blend(blue))
            if adjusted.ratio(against: backing) >= 4.6 { return adjusted.prismColor }
        }
        return target.prismColor
    }
}

@MainActor
struct PrismViewPaint {
    let font: NSFont
    let cell: CGSize
    private let ink: TerminalContrast
    private let fill: TerminalContrast
    private let paragraph: NSParagraphStyle

    init(font: NSFont, theme: TerminalTheme, dark: Bool) {
        self.font = font
        cell = CGSize(
            width: ("M" as NSString).size(withAttributes: [.font: font]).width,
            height: ceil(font.ascender - font.descender + font.leading))
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = cell.height
        style.maximumLineHeight = cell.height
        style.lineBreakMode = .byClipping
        style.baseWritingDirection = .leftToRight
        paragraph = style
        let palette = theme.palette
        ink = TerminalContrast(dark ? palette.foreground.dark : palette.foreground.light)
        fill = TerminalContrast(dark ? palette.background.dark : palette.background.light)
    }

    func colors(for glyph: PrismViewCell) -> (text: NSColor, backing: NSColor) {
        var text = glyph.foreground?.color ?? ink
        var backing = glyph.background?.color ?? fill
        if glyph.inverse { swap(&text, &backing) }
        return (text.readable(on: backing), backing.prismColor)
    }

    func text(_ lines: [[PrismViewCell]], breaks: inout [Int])
        -> NSAttributedString
    {
        let output = NSMutableAttributedString()
        let newline = NSAttributedString(
            string: "\n", attributes: attributes(for: PrismViewCell(text: "")))
        for (index, line) in lines.enumerated() {
            if index > 0 {
                breaks.append(output.length)
                output.append(newline)
            }
            append(line, to: output)
        }
        return output
    }

    private func append(_ line: [PrismViewCell], to output: NSMutableAttributedString) {
        guard let end = line.lastIndex(where: \.hasInk) else { return }
        var current = line[0]
        var run = ""
        for glyph in line[...end] where glyph.width > 0 {
            let simple = glyph.text.utf8.count <= 1 && glyph.width == 1
            if !simple || !glyph.sharesStyle(with: current) {
                append(run, style: current, to: output)
                current = glyph
                run = ""
            }
            if simple {
                run += glyph.text.isEmpty ? " " : glyph.text
            } else {
                output.append(measured(glyph))
            }
        }
        append(run, style: current, to: output)
    }

    private func append(
        _ run: String, style: PrismViewCell, to output: NSMutableAttributedString
    ) {
        guard !run.isEmpty else { return }
        output.append(NSAttributedString(string: run, attributes: attributes(for: style)))
    }

    // Fallback fonts need not measure exactly two Latin cells. Advance the
    // next glyph to the terminal's column, even for a composed character.
    private func measured(_ glyph: PrismViewCell) -> NSAttributedString {
        var attributes = attributes(for: glyph)
        let text = glyph.displayText(attributes: &attributes)
        if glyph.width == 1 { fitSymbol(text, attributes: &attributes) }
        let sample = NSAttributedString(string: text, attributes: attributes)
        let advance = CGFloat(glyph.width) * cell.width
        attributes[.kern] = advance - sample.size().width
        return NSAttributedString(string: text, attributes: attributes)
    }

    // TextKit may measure a single-cell symbol (e.g. ⏺) as text, then
    // substitute a wider color glyph at draw time. Fit that same fallback
    // before measuring. Leave explicit variants and the source bytes alone.
    private func fitSymbol(_ text: String, attributes: inout [NSAttributedString.Key: Any]) {
        guard text.unicodeScalars.count == 1, text.unicodeScalars.first?.properties.isEmoji == true,
            let face = attributes[.font] as? NSFont
        else { return }
        let fallback = CTFontCreateForString(
            face, text as CFString, CFRange(location: 0, length: text.utf16.count))
        guard CTFontGetSymbolicTraits(fallback).contains(.traitColorGlyphs) else { return }
        let width = (text as NSString).size(withAttributes: [.font: fallback]).width
        guard width > cell.width else { return }
        let size = CTFontGetSize(fallback) * cell.width / width
        let fitted = CTFontCreateCopyWithAttributes(fallback, size, nil, nil)
        attributes[.font] = fitted
        attributes[.baselineOffset] = (face.capHeight - CTFontGetCapHeight(fitted)) / 2
    }

    private func attributes(for glyph: PrismViewCell) -> [NSAttributedString.Key: Any] {
        let colors = colors(for: glyph)
        var face = font
        if glyph.bold { face = NSFontManager.shared.convert(face, toHaveTrait: .boldFontMask) }
        if glyph.italic {
            face = NSFontManager.shared.convert(face, toHaveTrait: .italicFontMask)
        }
        var attributes: [NSAttributedString.Key: Any] = [
            .font: face, .paragraphStyle: paragraph, .ligature: 0,
            .foregroundColor: colors.text, .backgroundColor: colors.backing,
            .underlineStyle: glyph.underline ? NSUnderlineStyle.single.rawValue : 0,
        ]
        // A private attribute keeps AppKit from handling URLs outside our checks.
        attributes[.terminalHyperlink] = glyph.hyperlink
        return attributes
    }
}
