// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonPrism
@testable import MoonRabbit

extension TerminalHostedAccessibilityTests {
    @Test
    func concealedCellsRetireEvenWhenThePaintDoesNotChange() {
        var style = LiveStyle()
        style.concealed = true
        style.hyperlink = "https://example.org/hidden"
        var frame = [[LiveCell(text: "x", style: style)]]
        let repaintMasked = frame.replaceFrame(with: [[LiveCell(text: "y", style: style)]])
        #expect(!repaintMasked)
        #expect(frame[0][0].text == "y")
        let repaintBlank = frame.replaceFrame(with: [prismLine(" ")])
        #expect(!repaintBlank)
        #expect(frame == [prismLine(" ")])
        let repaintVisible = frame.replaceFrame(with: [prismLine("z")])
        #expect(repaintVisible)
        #expect(frame == [prismLine("z")])
    }
}

extension TerminalWindowTests {
    @Test(arguments: [true, false])
    func livePrismProjectsReadableIndexedColors(dark: Bool) throws {
        let face = TerminalFontPreference.systemFont
        let paint = PrismViewPaint(font: face, theme: .moonRabbit, dark: dark)
        for index in UInt8.min...UInt8.max {
            var style = LiveStyle()
            style.foreground = .indexed(index)
            style.background = .indexed(index)
            let colors = paint.colors(for: style)
            let ink = try prismSample(colors.text)
            let background = try prismSample(colors.backing)
            #expect(ink.ratio(against: background) >= TerminalContrast.textMinimum)
        }
    }

    @Test
    func livePrismPreservesStylesAcrossRuns() throws {
        let view = PrismTerminalView(220, 160)
        var style = LiveStyle()
        style.foreground = .rgb(0, 0, 0)
        style.background = .indexed(196)
        style.bold = true
        style.italic = true
        style.underline = true
        style.inverse = true
        let decorated = LiveCell(text: "R", style: style)
        view.show([[prismCell("X"), decorated]], cursor: nil)
        let text = view.attributedString()
        #expect(text.string == "XR")
        #expect(
            text.attribute(.underlineStyle, at: 1, effectiveRange: nil) as? Int
                == NSUnderlineStyle.single.rawValue)
        let red = try #require(
            text.attribute(.foregroundColor, at: 1, effectiveRange: nil) as? NSColor)
        #expect(red.usingColorSpace(.sRGB)?.redComponent == 1)
        #expect(red.usingColorSpace(.sRGB)?.greenComponent == 0)
        try checkMaskedLink(in: view)
    }

    private func checkMaskedLink(in view: PrismTerminalView) throws {
        var style = LiveStyle()
        style.hyperlink = "https://example.org/é"
        style.concealed = true
        let wide = LiveCell(text: "界", width: 2, style: style)
        view.show([[wide, LiveCell(width: 0, style: style), prismCell("X")]], cursor: nil)
        view.selectAll(nil)
        #expect(view.accessibilityValue() == "  X")
        #expect(view.selectedPlainText == "  X")
        let text = view.attributedString()
        #expect(text.attribute(.terminalHyperlink, at: 0, effectiveRange: nil) == nil)

        style.concealed = false
        for path in ["é", "e\u{301}"] {
            let link = "https://example.org/" + path
            style.hyperlink = link
            view.show([[LiveCell(text: "X", style: style)]], cursor: nil)
            let attr = view.attributedString().attribute(
                .terminalHyperlink, at: 0, effectiveRange: nil)
            let target = try #require(attr as? String)
            #expect(target.utf8.elementsEqual(link.utf8))
        }
    }

    @Test
    func livePrismDrawsVisibleCursorAndAccessibleText() throws {
        let view = PrismTerminalView(300, 200)
        let window = NSWindow(
            contentRect: view.frame, styleMask: [], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = view
        view.applyTheme(.mercuryMist)
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let requested = try #require(NSAppearance(named: name))
            window.appearance = requested
            view.layoutSubtreeIfNeeded()
            // Compare an implicit margin with the equivalent full grid.
            for line in [prismLine("M"), ["M", "", ""].map({ prismCell($0) })] {
                view.show([line], cursor: (0, 2))
                #expect(view.accessibilityValue() == "M")
                let cursor = try prismPixels(in: view)
                let background = try prismPixel(cursor, x: 40, y: 3)
                try expectPrismInk(in: cursor, against: background, cell: view.minimumViewportSize)
                let ink = try prismPixel(cursor, x: Int(view.minimumViewportSize.width), y: 3)
                #expect(ink.ratio(against: background) >= TerminalContrast.nonTextMinimum)
                view.show([line], cursor: nil)
                let hidden = try prismPixels(in: view)
                let cleared = try prismPixel(hidden, x: Int(view.minimumViewportSize.width), y: 3)
                #expect(cleared.ratio(against: background) < 1.05)
            }
        }
    }

    @Test
    func livePrismDoesNotSubstituteLaterCellContentsOnCopy() {
        let view = PrismTerminalView(320, 140)
        view.showRows("é")
        view.selectAll(nil)
        view.applyTheme(.marsAfterglow)
        #expect(view.selectedRange().length == 1)
        view.showRows("e\u{301}")
        #expect(view.string.utf8.elementsEqual("e\u{301}".utf8))
        #expect(view.selectedRange().length == 0)
    }

    @Test
    func livePrismRendersTextUnderTheSameGridAsTheCursor() throws {
        let view = PrismTerminalView(420, 220)
        let line = prismLine("MMA")
        let full = [
            prismCell("界", width: 2), prismCell("", width: 0),
            prismCell("A"),
        ]
        view.show([line, full], cursor: nil)
        let layout = try #require(view.layoutManager)
        let container = try #require(view.textContainer)
        layout.ensureLayout(for: container)
        let normal = layout.location(forGlyphAt: layout.glyphIndexForCharacter(at: 2))
        let wide = layout.location(forGlyphAt: layout.glyphIndexForCharacter(at: 5))
        #expect(abs(normal.x - wide.x) < 0.5)
        #expect(abs(normal.x - view.minimumViewportSize.width) <= 1)
    }

    @Test
    func livePrismViewportKeepsTheLastCellInView() throws {
        let view = PrismTerminalView(515, 325)
        let original = CGRect(x: 0, y: 0, width: 515, height: 325)
        #expect(view.frame == original)
        let row = Array(repeating: prismCell("M"), count: view.columns)
        let screen = Array(repeating: row, count: view.rows)
        view.show(screen, cursor: (view.rows - 1, view.columns - 1))
        let layout = try #require(view.layoutManager)
        let container = try #require(view.textContainer)
        layout.ensureLayout(for: container)
        let lines = layout.usedRect(for: container)
        #expect(view.frame == original)
        #expect(view.textContainerOrigin == .zero)
        #expect(lines.maxY <= view.bounds.height)
        #expect(lines.maxY > view.bounds.height - view.minimumViewportSize.height)
        #expect(lines.maxX <= view.bounds.width)
        #expect(lines.maxX > view.bounds.width - view.minimumViewportSize.width / 2)
        let last = layout.glyphIndexForCharacter(at: view.string.utf16.count - 1)
        let bottom = layout.lineFragmentRect(forGlyphAt: last, effectiveRange: nil)
        #expect(bottom.maxY == lines.maxY)
    }

    @Test
    func onlyTheSoftWrapDisappearsBesideALiteralSeparator() {
        let view = PrismTerminalView(340, 160)
        let first = prismLine("A\u{2028}")
        let second = [prismCell("\u{2029}", underline: true), prismCell("B")]
        view.show([first, second], cursor: nil, joins: [false, true])
        #expect(view.string == "A�\n�B")
        let span = NSRange(1..<3)
        view.setAccessibilitySelectedTextRange(span)
        #expect(view.selectedRange() == NSRange(1..<4))
        #expect(view.accessibilitySelectedText() == "\u{2028}\u{2029}")
        let styled = view.accessibilityAttributedString(for: span)
        #expect(styled?.string == "\u{2028}\u{2029}")
        #expect(styled?.attribute(.underlineStyle, at: 1, effectiveRange: nil) as? Int == 1)
        #expect(styled?.attribute(.terminalSeparator, at: 1, effectiveRange: nil) == nil)
        #expect(view.accessibilityRange(forLine: 0) == NSRange(0..<4))
    }

    @Test
    func livePrismKeepsUnicodeSeparatorsInsidePhysicalCells() {
        let view = PrismTerminalView(340, 160)
        let row = prismLine("A\u{2028}\u{2029}B")
        view.show([row], cursor: nil)
        #expect(view.string == "A��B")
        view.select(1..<3)
        #expect(view.selectedPlainText == "\u{2028}\u{2029}")
        var replaced = row
        replaced[1] = prismCell("\u{2029}")
        view.show([replaced], cursor: nil)
        #expect(view.string == "A��B")
        #expect(view.selectedPlainText == nil)
        view.select(1..<2)
        replaced[1] = prismCell("�")
        view.show([replaced], cursor: nil)
        #expect(view.selectedPlainText == nil)
        #expect(view.accessibilityValue() == "A�\u{2029}B")
    }

    private func prismPixels(in view: NSView) throws -> NSBitmapImageRep {
        let pixels = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: pixels)
        return pixels
    }

    private func expectPrismInk(
        in image: NSBitmapImageRep, against background: TerminalContrast,
        cell: CGSize
    ) throws {
        var maximum = 0.0
        let scale = image.pixelsWide / Int(image.size.width)
        for y in 0..<Int(cell.height) * scale {
            for x in 0..<(Int(cell.width) * scale / 2) {
                let color = try #require(image.colorAt(x: x, y: y))
                maximum = max(maximum, try prismSample(color).ratio(against: background))
            }
        }
        #expect(maximum >= TerminalContrast.textMinimum)
    }

    private func prismPixel(_ image: NSBitmapImageRep, x: Int, y: Int) throws
        -> TerminalContrast
    {
        let scaled = image.pixelsWide / Int(image.size.width)
        let color = try #require(image.colorAt(x: x * scaled, y: y * scaled))
        return try prismSample(color)
    }

    private func prismSample(_ color: NSColor) throws -> TerminalContrast {
        let rgb = try #require(color.usingColorSpace(.sRGB))
        return TerminalContrast(
            red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
    }
}
