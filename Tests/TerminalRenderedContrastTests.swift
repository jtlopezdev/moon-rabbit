@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: TerminalTheme.allCases)
    func tabTitleRetainsContrastWhenDimmedAcrossAppearances(_ theme: TerminalTheme) async throws {
        let (controller, window) = try AppFixture(.waitingForInput).scoped().firstWindow()
        controller.simulateTerminalTitle("M")
        await drainTerminalCallbacks()
        let title = try #require(window.tab.attributedTitle)
        try #require(title.string == "M")
        let attributes = title.attributes(at: 0, effectiveRange: nil)
        #expect(attributes[.foregroundColor] == nil)
        #expect(attributes[.font] == nil)
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try #require(NSAppearance(named: name))
            let ratio = try dimmedTabContrast(
                title, over: theme.backgroundColor, appearance: appearance)
            #expect(ratio >= TerminalContrast.textMinimum, "Dimmed tab in \(name)")
        }
    }

    private func dimmedTabContrast(
        _ title: NSAttributedString, over background: NSColor, appearance: NSAppearance
    ) throws -> Double {
        let pixels = try bitmap(width: 40, height: 40) {
            appearance.performAsCurrentDrawingAppearance {
                background.setFill()
                NSRect(x: 0, y: 0, width: 40, height: 40).fill()
                NSGraphicsContext.current?.cgContext.scaleBy(x: 2, y: 2)
                // Simulate dimming without depending on private AppKit tab subviews.
                let sample = NSMutableAttributedString(attributedString: title)
                let range = NSRange(location: 0, length: sample.length)
                let ink = NSColor.textColor.withAlphaComponent(0.25)
                sample.addAttribute(.foregroundColor, value: ink, range: range)
                sample.addAttribute(.font, value: NSFont.systemFont(ofSize: 12), range: range)
                sample.draw(at: NSPoint(x: 3, y: 2))
            }
        }
        let backing = try contrastColor(#require(pixels.colorAt(x: 0, y: 0)))
        let ratios = try glyphContrasts(in: pixels, columns: 0..<40, against: backing).sorted()
        // Require at least 5% of this fixed sample, so a few bright edges cannot pass.
        return ratios[ratios.count * 95 / 100]
    }

    @Test(arguments: TerminalTheme.allCases, [false, true])
    func terminalRendersStyledTextAtMinimumContrast(_ theme: TerminalTheme, dark: Bool) async throws
    {
        let (_, controller, window) = try HostedCommandWindow(shellFixture(contrastShell))
            .openWindow()
        let appearance = try #require(NSAppearance(named: dark ? .darkAqua : .aqua))
        window.appearance = appearance
        controller.applyTheme(theme)
        let terminal = controller.terminal
        terminal.applyFont(.monospacedSystemFont(ofSize: 28, weight: .heavy))
        try await waitFor("the styled terminal text to appear") {
            terminal.accessibilityValue()?.contains("contrast-ready") == true
                && appearanceMatches(appearance, in: controller, theme: theme)
        }
        try #require(!window.isVisible && window.firstResponder === terminal)
        try expectContrast(in: terminal, theme: theme, dark: dark)
    }

    private func expectContrast(
        in terminal: PrismTerminalView, theme: TerminalTheme, dark: Bool
    ) throws {
        let styles = ["ANSI", "indexed", "truecolor", "dim", "inverse", "default", "selection"]
        let selected = styles.count - 1
        let row = terminal.accessibilityRange(forLine: selected)
        terminal.setAccessibilitySelectedTextRange(NSRange(location: row.location, length: 2))
        try #require(terminal.accessibilitySelectedText() == " M")
        let pixels = try styles.indices.map { try terminal.renderedContrast(line: $0) }
        for (line, style) in styles.enumerated() {
            let sample = "\(theme.title), \(dark ? "dark" : "light"), \(style)"
            #expect(pixels[line].ratio >= TerminalContrast.textMinimum, "Rendered: \(sample)")
            let colors = try terminal.styledContrast(line: line, selected: line == selected)
            #expect(colors >= TerminalContrast.textMinimum, "Text attributes: \(sample)")
        }
        let mark = pixels[selected].background
        let adjacent = pixels[selected - 1].background
        let indicator = mark.ratio(against: adjacent)
        #expect(indicator >= TerminalContrast.nonTextMinimum, "Selection \(mark) over \(adjacent)")
        try terminal.expectCursorContrast()
    }

    @Test(arguments: [false, true])
    func selectionKeepsProgramColorsAfterFocusLeaves(dark: Bool) async throws {
        let (_, controller, window) = try HostedCommandWindow(.waitingForInput).openWindow()
        let view = controller.terminal
        let activity = TerminalCopyActivity(
            defaults: privateDefaults().defaults, pasteboard: privatePasteboard())
        view.recordCopy(with: activity)
        let appearance = try #require(NSAppearance(named: dark ? .darkAqua : .aqua))
        window.appearance = appearance
        view.applyFont(.monospacedSystemFont(ofSize: 28, weight: .heavy))
        try await eventually(appearanceMatches(appearance, in: controller))
        // Match the RGB values of AppKit's inactive fills, but keep them as ordinary cells.
        let gray = dark ? 70 : 220
        view.feed(text: "\u{1b}[48;2;\(gray);\(gray);\(gray)m M\u{1b}[0m\r\n M\r\n")
        let old = try view.renderedContrast(line: 0)
        #expect(abs(old.background.red * 255 - Double(gray)) < 1)
        let source = view.attributedString().attributedSubstring(from: NSRange(0..<2))
        view.select(0..<2)
        try #require(window.makeFirstResponder(nil) && window.firstResponder !== view)
        let selected = try view.renderedContrast(line: 0)
        let adjacent = try view.renderedContrast(line: 1).background
        #expect(selected.background.ratio(against: adjacent) >= TerminalContrast.nonTextMinimum)
        #expect(selected.ratio >= TerminalContrast.textMinimum)
        #expect(view.selectedPlainText == " M")
        #expect(view.accessibilityAttributedString(for: NSRange(0..<2)) == source)
        view.select(0..<0)
        let new = try view.renderedContrast(line: 0)
        #expect(new.ratio == old.ratio && new.background.ratio(against: old.background) == 1)
    }

    private var contrastShell: String {
        #"""
        printf '\033[32m M\033[0m\n'
        printf '\033[38;5;21m M\033[0m\n'
        printf '\033[38;2;100;110;120;48;2;100;110;120m M\033[0m\n'
        printf '\033[2;38;2;100;110;120;48;2;100;110;120m M\033[0m\n'
        printf '\033[7;38;2;110;112;115;48;2;110;111;115m M\033[0m\n'
        printf ' M\n M\ncontrast-ready\n'
        IFS= read -r line
        """#
    }
}

extension PrismTerminalView {
    func renderedTerminal(crop: NSRect, scale: CGFloat = 1) throws -> NSBitmapImageRep {
        let width = Int((crop.width * scale).rounded())
        let height = Int((crop.height * scale).rounded())
        let pixels = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
        pixels.size = crop.size
        cacheDisplay(in: crop, to: pixels)
        return pixels
    }

    fileprivate func styledContrast(line: Int, selected: Bool) throws -> Double {
        let range = accessibilityRange(forLine: line)
        let text = try #require(accessibilityAttributedString(for: range))
        let attributes =
            selected ? selectedTextAttributes : text.attributes(at: 1, effectiveRange: nil)
        let ink = try #require(attributes[.foregroundColor] as? NSColor)
        let fill = try #require(attributes[.backgroundColor] as? NSColor)
        let highlight = try contrastColor(resolvedColor(fill))
        return try contrastColor(resolvedColor(ink)).ratio(against: highlight)
    }

    fileprivate func expectCursorContrast() throws {
        let rect = cursorRect
        try #require(rect.minX == 0 && rect.minY > 0)
        let crop = rect.union(rect.offsetBy(dx: 4, dy: 0)).integral
        let pixels = try renderedTerminal(crop: crop)
        let caret = try contrastColor(#require(pixels.colorAt(x: 1, y: pixels.pixelsHigh / 2)))
        let fill = try contrastColor(#require(pixels.colorAt(x: 5, y: pixels.pixelsHigh / 2)))
        #expect(caret.ratio(against: fill) >= TerminalContrast.nonTextMinimum)
    }

    fileprivate func renderedContrast(line: Int) throws -> (
        ratio: Double, background: TerminalContrast
    ) {
        let window = try #require(self.window)
        let range = accessibilityRange(forLine: line)
        try #require(accessibilityString(for: range) == " M\n")
        let space = try window.contrastCell(at: range.location, in: self)
        let glyph = try window.contrastCell(at: range.location + 1, in: self)
        let crop = space.union(glyph).integral
        let pixels = try renderedTerminal(crop: crop)
        let fill = try #require(
            pixels.colorAt(x: Int(space.midX - crop.minX), y: pixels.pixelsHigh / 2))
        let background = try contrastColor(fill)
        let left = Int(ceil(glyph.minX - crop.minX))
        let right = Int(floor(glyph.maxX - crop.minX))
        let ratios = try glyphContrasts(in: pixels, columns: left..<right, against: background)
            .sorted()
        try #require(!ratios.isEmpty)
        // The heavy M must contain both the neighboring space's fill and solid ink.
        #expect(ratios[ratios.count * 5 / 100] == 1, "Missing background on line \(line)")
        return (ratios[ratios.count * 95 / 100], background)
    }
}

extension NSWindow {
    fileprivate func contrastCell(at index: Int, in terminal: NSView) throws -> NSRect {
        let frame = terminal.accessibilityFrame(for: NSRange(location: index, length: 1))
        try #require(!frame.isEmpty)
        return terminal.convert(convertFromScreen(frame), from: nil)
    }
}

@MainActor
func glyphContrasts(
    in pixels: NSBitmapImageRep, columns: Range<Int>, against background: TerminalContrast
) throws -> [Double] {
    try #require(pixels.pixelsHigh > 2 && !columns.isEmpty)
    // Every pixel counts. Repeated colors against this backing need only one sRGB conversion.
    var byColor = [NSColor: Double]()
    var ratios = [Double]()
    let rows = 1..<(pixels.pixelsHigh - 1)
    ratios.reserveCapacity(columns.count * rows.count)
    for x in columns {
        for y in rows {
            let pixel = pixels.colorAt(x: x, y: y)
            if let pixel, let ratio = byColor[pixel] {
                ratios.append(ratio)
            } else {
                let color = try #require(pixel, "Missing pixel at \(x), \(y)")
                let ratio = try contrastColor(color).ratio(against: background)
                byColor[color] = ratio
                ratios.append(ratio)
            }
        }
    }
    return ratios
}

@MainActor
func contrastColor(_ pixel: NSColor) throws -> TerminalContrast {
    let color = try #require(pixel.usingColorSpace(.sRGB))
    return TerminalContrast(
        red: Double(color.redComponent), green: Double(color.greenComponent),
        blue: Double(color.blueComponent))
}
