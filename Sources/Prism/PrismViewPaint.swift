// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismColor {
    var fill: NSColor { color.prismColor }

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

extension PrismStyle {
    var visibleLink: String? { concealed ? nil : hyperlink }
    var drawsUnderline: Bool { underline || visibleLink != nil }

    func matches(_ other: Self) -> Bool {
        foreground == other.foreground && background == other.background
            && bold == other.bold && italic == other.italic
            && drawsUnderline == other.drawsUnderline && inverse == other.inverse
            && (visibleLink ?? "").utf8.elementsEqual((other.visibleLink ?? "").utf8)
    }
}

extension PrismCell {
    fileprivate var ink: String { style.concealed ? (width == 2 ? "  " : " ") : text }

    // String equality folds canonically equivalent spellings. A repaint
    // must preserve the exact bytes that Copy and accessibility will read.
    func matches(_ other: Self) -> Bool {
        width == other.width && style.matches(other.style)
            && ink.utf8.elementsEqual(other.ink.utf8)
    }

    // Keep the literal cell on its one-unit placeholder. AppKit otherwise
    // starts a new physical line before the rest of the terminal row.
    func displayText(attributes: inout [NSAttributedString.Key: Any]) -> String {
        let text = ink
        if text.isEmpty { return String(repeating: " ", count: width) }
        switch text {
        case "\u{2028}", "\u{2029}":
            attributes[.terminalSeparator] = text
            return "�"
        default: return text
        }
    }

    var hasInk: Bool { !ink.isEmpty || style.drawsUnderline || style.inverse }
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

    func colors(for glyph: PrismStyle, over margin: PrismColor? = nil)
        -> (text: NSColor, backing: NSColor)
    {
        var text = glyph.foreground?.color ?? ink
        var backing = (glyph.background ?? margin)?.color ?? fill
        if glyph.inverse { swap(&text, &backing) }
        return (text.readable(on: backing), backing.prismColor)
    }

    func text(_ lines: [[PrismCell]], breaks: inout [Int], stored: Bool = false)
        -> NSAttributedString
    {
        let output = NSMutableAttributedString()
        let newline = NSAttributedString(
            string: "\n", attributes: attributes(for: PrismStyle()))
        for (index, line) in lines.enumerated() {
            if index > 0 {
                breaks.append(output.length)
                output.append(newline)
            }
            append(line, stored: stored, to: output)
        }
        return output
    }

    private func append(_ line: [PrismCell], stored: Bool, to output: NSMutableAttributedString) {
        // Normal-page prefixes already omit padding. A gap before a printed
        // cell may now end a row, but it still belongs to the logical line.
        guard let end = stored ? line.indices.last : line.lastIndex(where: \.hasInk) else { return }
        var current = line[0].style
        var run = ""
        for glyph in line[...end] where glyph.width > 0 {
            let text = glyph.ink
            let simple = text.utf8.count <= 1 && glyph.width == 1
            if !simple || !glyph.style.matches(current) {
                append(run, style: current, to: output)
                current = glyph.style
                run = ""
            }
            if simple {
                run += text.isEmpty ? " " : text
            } else {
                output.append(measured(glyph))
            }
        }
        append(run, style: current, to: output)
    }

    private func append(
        _ run: String, style: PrismStyle, to output: NSMutableAttributedString
    ) {
        guard !run.isEmpty else { return }
        output.append(NSAttributedString(string: run, attributes: attributes(for: style)))
    }

    // Fallback fonts need not measure exactly two Latin cells. Advance the
    // next glyph to the terminal's column, even for a composed character.
    private func measured(_ glyph: PrismCell) -> NSAttributedString {
        var attributes = attributes(for: glyph.style)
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

    private func attributes(for glyph: PrismStyle) -> [NSAttributedString.Key: Any] {
        let colors = colors(for: glyph)
        var face = font
        if glyph.bold { face = NSFontManager.shared.convert(face, toHaveTrait: .boldFontMask) }
        if glyph.italic {
            face = NSFontManager.shared.convert(face, toHaveTrait: .italicFontMask)
        }
        var attributes: [NSAttributedString.Key: Any] = [
            .font: face, .paragraphStyle: paragraph, .ligature: 0,
            .foregroundColor: colors.text, .backgroundColor: colors.backing,
            .underlineStyle: glyph.drawsUnderline ? NSUnderlineStyle.single.rawValue : 0,
        ]
        // A private attribute keeps AppKit from handling URLs outside our checks.
        attributes[.terminalHyperlink] = glyph.visibleLink
        return attributes
    }
}

extension Array where Element == [PrismCell] {
    /// Always retire the previous cells, even if only concealed content changed.
    /// Return whether AppKit needs to rebuild the attributed text.
    mutating func replaceFrame(with next: Self) -> Bool {
        let unchanged = elementsEqual(next) { old, new in
            guard old.count == new.count else { return false }
            // Most rows share immutable engine storage between frames.
            return old.withUnsafeBufferPointer { lhs in
                new.withUnsafeBufferPointer { rhs in
                    lhs.baseAddress == rhs.baseAddress || lhs.elementsEqual(rhs) { $0.matches($1) }
                }
            }
        }
        self = next
        return !unchanged
    }
}
