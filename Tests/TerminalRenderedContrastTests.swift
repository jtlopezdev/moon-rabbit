import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: TerminalTheme.allCases)
    func tabTitleRetainsContrastWhenDimmedAcrossAppearances(_ theme: TerminalTheme) throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        controller.simulateTerminalTitle("M")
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
}

extension TerminalWindowTests {
    @Test(arguments: TerminalTheme.allCases, [false, true])
    func terminalRendersStyledTextAtMinimumContrast(_ theme: TerminalTheme, dark: Bool) async throws
    {
        // Keep native geometry for accessibility without presenting a window for each sample.
        let controller = TerminalWindowController()
        let window = try #require(controller.window)
        defer {
            controller.window?.close()
            #expect(controller.activePane.session.isClosed)
        }
        window.contentView?.layoutSubtreeIfNeeded()
        controller.activePane.session.launch(shellFixture(contrastShell))
        let appearance = try #require(NSAppearance(named: dark ? .darkAqua : .aqua))
        window.appearance = appearance
        controller.applyTheme(theme)
        let terminal = controller.terminal
        try terminal.setUseMetal(false)
        terminal.font = .monospacedSystemFont(ofSize: 28, weight: .heavy)
        try await waitFor("the styled terminal text to appear") {
            (terminal.accessibilityValue() as? String)?.contains("contrast-ready") == true
                && appearanceMatches(appearance, in: controller, theme: theme)
        }
        #expect(!window.isVisible)
        // Use the normal frame preparation path without waiting for a visible display link.
        let viewState = try #require(terminal.captureFrameViewState())
        _ = terminal.prepareFrame(viewState: viewState)
        try expectContrast(in: terminal, viewState: viewState, theme: theme, dark: dark)
    }

    private func expectContrast(
        in terminal: LocalProcessTerminalView, viewState: FrameViewState, theme: TerminalTheme,
        dark: Bool
    ) throws {
        let styles = ["ANSI", "indexed", "truecolor", "dim", "inverse", "default"]
        let metalRuns = try resolvedMetalRuns(
            in: terminal, viewState: viewState, rows: styles.count)
        for (line, style) in styles.enumerated() {
            let sample = "\(theme.title), \(dark ? "dark" : "light"), \(style)"
            let ratio = try renderedContrast(in: terminal, line: line)
            #expect(ratio >= TerminalContrast.textMinimum, "Core Graphics: \(sample)")
            let run = metalRuns[line]
            let foreground = try contrastColor(run.foreground)
            let background = try contrastColor(run.background)
            #expect(
                foreground.ratio(against: background) >= TerminalContrast.textMinimum,
                "Metal: \(sample)")
        }
    }

    private func resolvedMetalRuns(
        in terminal: LocalProcessTerminalView, viewState: FrameViewState, rows: Int
    ) throws -> [PlainRunStyle] {
        let builder = SnapshotTextBuilder()
        var runs: [PlainRunStyle] = []
        terminal.withSnapshotForDrawing(viewState: viewState) { snapshot, context in
            runs = (snapshot.yDisp..<(snapshot.yDisp + rows)).compactMap { row in
                guard let line = snapshot.row(atAbsolute: row),
                    let plain = builder.plainRow(row: line, absoluteRow: row, context: context),
                    plain.codes.dropFirst().first == UInt8(ascii: "M")
                else { return nil }
                return plain.runs.first { $0.start <= 1 && $0.end > 1 }?.style
            }
        }
        try #require(runs.count == rows)
        return runs
    }

    private var contrastShell: String {
        #"""
        printf '\033[32m M\033[0m\n'
        printf '\033[38;5;21m M\033[0m\n'
        printf '\033[38;2;100;110;120;48;2;100;110;120m M\033[0m\n'
        printf '\033[2;38;2;100;110;120;48;2;100;110;120m M\033[0m\n'
        printf '\033[7;38;2;110;112;115;48;2;110;111;115m M\033[0m\n'
        printf ' M\ncontrast-ready'
        IFS= read -r line
        """#
    }

    func renderedTerminal(
        _ terminal: LocalProcessTerminalView, crop: NSRect, scale: CGFloat = 1
    ) throws -> NSBitmapImageRep {
        let backing = try #require(terminal.layer?.backgroundColor)
        let width = Int((crop.width * scale).rounded())
        let height = Int((crop.height * scale).rounded())
        return try bitmap(width: width, height: height) {
            let context = NSGraphicsContext.current?.cgContext
            context?.scaleBy(x: scale, y: scale)
            context?.translateBy(x: -crop.minX, y: -crop.minY)
            terminal.draw(crop)
            // SwiftTerm clears the draw region. Composite the view's layer behind it.
            context?.setBlendMode(.destinationOver)
            context?.setFillColor(backing)
            context?.fill(crop)
        }
    }

    private func renderedContrast(in terminal: LocalProcessTerminalView, line: Int) throws -> Double
    {
        let window = try #require(terminal.window)
        let range = terminal.accessibilityRange(forLine: line)
        try #require(terminal.accessibilityString(for: range) == " M\n")
        let space = try contrastCell(at: range.location, in: terminal, window: window)
        let glyph = try contrastCell(at: range.location + 1, in: terminal, window: window)
        let crop = space.union(glyph).integral
        let pixels = try renderedTerminal(terminal, crop: crop)
        let fill = try #require(
            pixels.colorAt(x: Int(space.midX - crop.minX), y: pixels.pixelsHigh / 2))
        let background = try contrastColor(fill)
        let left = Int(ceil(glyph.minX - crop.minX))
        let right = Int(floor(glyph.maxX - crop.minX))
        let ratios = try glyphContrasts(in: pixels, columns: left..<right, against: background)
        return try #require(ratios.max())
    }

    private func contrastCell(at index: Int, in terminal: NSView, window: NSWindow) throws -> NSRect
    {
        let frame = terminal.accessibilityFrame(for: NSRange(location: index, length: 1))
        try #require(!frame.isEmpty)
        return terminal.convert(window.convertFromScreen(frame), from: nil)
    }

    private func glyphContrasts(
        in pixels: NSBitmapImageRep, columns: Range<Int>, against background: TerminalContrast
    ) throws -> [Double] {
        var ratios = [Double]()
        for x in columns {
            for y in 1..<(pixels.pixelsHigh - 1) {
                let pixel = try #require(pixels.colorAt(x: x, y: y))
                ratios.append(try contrastColor(pixel).ratio(against: background))
            }
        }
        return ratios
    }

    func contrastColor(_ pixel: NSColor) throws -> TerminalContrast {
        let color = try #require(pixel.usingColorSpace(.sRGB))
        return TerminalContrast(
            red: Double(color.redComponent), green: Double(color.greenComponent),
            blue: Double(color.blueComponent))
    }

    private func contrastColor(_ color: PlainColor) throws -> TerminalContrast {
        switch color {
        case .rgb(let value):
            return TerminalContrast(
                red: Double(value & 255) / 255, green: Double((value >> 8) & 255) / 255,
                blue: Double((value >> 16) & 255) / 255)
        case .color(let native):
            return try contrastColor(native)
        }
    }
}
