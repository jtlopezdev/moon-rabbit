@testable import MoonRabbit

extension TerminalWindowTests {
    // The two samples reverse the relationship between occupied columns and UTF-16 length.
    @Test(arguments: [("界", 2), ("e\u{301}", 1)])
    func nativeSelectionAgreesWithAccessibleTextAndCopy(_ text: String, _ columns: Int) async throws
    {
        let (app, terminal, board) = try PrismDragFixture.launchWithMenu(selectionFixture(text))
        let window = try #require(terminal.window)
        window.makeKeyAndOrderFront(nil)
        try await eventually(terminal.visibleRowsText(2..<3), equals: ["ready"])
        try #require(terminal.clipboard === board)
        try #require(board.setString("untouched", forType: .string))
        let previous = board.changeCount
        try terminal.checkSelection(text, columns: columns)
        #expect(board.changeCount == previous)
        #expect(board.string(forType: .string) == "untouched")
        try #require(window.firstResponder === terminal)
        try app.expectFreshCopy(text, in: window, board: board)
    }

    @Test(arguments: [false, true])
    func selectionAfterExitKeepsTheResultReady(mouseReporting: Bool) async throws {
        let mode = mouseReporting ? #"\033[?1003h\033[?1006h"# : ""
        let script = #"printf '\#(mode)\033]7501;state=done\007xresult!\n'; exit 0"#
        let board = privatePasteboard()
        let (app, controller) = try AppFixture(shellFixture(script), board: board).openController()
        let terminal = controller.terminal
        let window = try #require(controller.window)
        try await waitFor("the exited shell's result") {
            window.title == "Moon Rabbit — Shell exited" && window.subtitle == "Result Ready"
        }
        let episode = try #require(controller.activePane.attentionEpisodes[.resultReady])
        try #require(terminal.visibleRowsText(0..<1) == ["xresult!"])
        try #require(terminal.session.machine.phase == .ended(.exited(0)))
        #expect(terminal.session.machine.wheelReport(lines: 1, column: 0, row: 0) == nil)
        try #require(terminal.clipboard === board)
        terminal.setAccessibilitySelectedTextRange(NSRange(location: 1, length: 6))
        #expect(controller.activePane.attentionEpisodes[.resultReady] == episode)
        #expect(terminal.accessibilitySelectedText() == "result")
        try app.expectFreshCopy("result", in: window, board: board)
        await drainTerminalCallbacks()
        #expect(controller.activePane.attentionEpisodes[.resultReady] == episode)
        #expect(window.subtitle == "Result Ready")
    }

    @Test
    func exitedMouseReportingCannotInterceptANativeDrag() async throws {
        let fixture = try PrismDragFixture().scoped()
        let pane = fixture.view
        let session = fixture.session
        session.launch(
            shellFixture(
                #"""
                /bin/stty -echo || exit 1
                printf '\033[?1003;1006hxresult!'
                IFS= read -r line || exit 2
                printf '\033]7501;state=done\007'
                """#))
        try await pane.expectVisibleLine("xresult!")
        try #require(session.machine.wheelReport(lines: 1, column: 0, row: 0) != nil)
        pane.send(txt: "\n")
        try await eventually(session.machine.phase == .ended(.exited(0)))
        let episode = try #require(session.attentionEpisodes[.resultReady])
        let sent = session.inputRevision
        try pane.dragMiddle(6, cell: pane.selectionCellSize())
        fixture.expectBoard()
        #expect(pane.accessibilitySelectedText() == "result")
        pane.copy(nil)
        fixture.expectBoard("result", writes: 1)
        #expect(session.inputRevision == sent)
        #expect(session.attentionEpisodes[.resultReady] == episode)
    }

    private func selectionFixture(_ text: String) -> ShellLaunchPlan {
        let ruler = #"\033[48;2;255;0;0m \033[48;2;0;255;0m "#
        return shellFixture(
            "printf 'A\(text)B\\n\(ruler)\(ruler)\\033[0m\\nready'; IFS= read -r line")
    }

    @Test
    func scrollingDuringADragRetiresItAndNewSelectionCopiesVisibleHistory() async throws {
        let script = "/usr/bin/jot -w 'row %d 界' 200; printf 'ready'; IFS= read -r line"
        let (app, pane, board) = try PrismDragFixture.launchWithMenu(shellFixture(script))
        let window = try #require(pane.window)
        try await eventually(pane.accessibleOutput?.hasSuffix("ready") == true)
        try #require(pane.clipboard === board)
        let before = board.changeCount
        let selected = try selectHistory(in: pane)
        #expect(try firstHistoryRow(in: pane) == selected.row)
        pane.expectSelectedHistory(selected.text)
        #expect(board.changeCount == before)
        #expect(window.firstResponder === pane)
        try app.expectFreshCopy(selected.text, in: window, board: board)
        try await pane.expectSelectionStopped(selected, board: board)
    }

    private func selectHistory(in pane: PrismTerminalView) throws -> (row: Int, text: String) {
        let cell = try pane.selectionCellSize()
        let first = try firstHistoryRow(in: pane)
        let anchor = first + 3
        let window = try #require(pane.window as? PrismTrackingWindow)
        let top = NSPoint(x: 1, y: 0.5 * cell.height)
        // Scrolling before release must retire the old drag. Never copy the
        // same coordinates from a different set of rows.
        let down = NSPoint(x: 4 * cell.width + 1, y: 3.5 * cell.height)
        try window.drag(pane, from: down, to: top) { _ in
            #expect(pane.selectedPlainText?.hasPrefix("row \(first) 界\n") == true)
            pane.session.scroll(by: 3)
            #expect(pane.accessibilitySelectedText() == nil)
        }
        #expect(pane.selectedPlainText == nil)
        let row = try firstHistoryRow(in: pane)
        try #require(row == first - 3)
        let start = NSPoint(x: 4 * cell.width + 1, y: 6.5 * cell.height)
        try pane.dragSelection(from: start, to: top)
        return (row, (row..<anchor).map { "row \($0) 界\n" }.joined() + "row ")
    }
}

extension PrismTerminalView {
    fileprivate func checkSelection(_ text: String, columns: Int) throws {
        let cell = try selectionCellSize()
        let before = try selectionSamples(cell: cell)
        try dragMiddle(columns, cell: cell)
        let after = try selectionSamples(cell: cell)
        let changed = before.indices.filter { before[$0] != after[$0] }
        #expect(changed == Array(1...columns))
        try expectAccessibleMiddle(text: text, columns: columns, cell: cell)
    }

    fileprivate func dragMiddle(_ cells: Int, cell: CGSize) throws {
        let y = cell.height / 2
        try dragSelection(
            from: NSPoint(x: cell.width + 1, y: y),
            to: NSPoint(x: CGFloat(cells + 1) * cell.width - 1, y: y))
    }

    // Draw the first two rows at backing resolution. The second row marks four
    // alternating red and green cells independently of the accessibility API.
    fileprivate func selectionSamples(cell: CGSize) throws -> [NSColor] {
        let scale = try #require(window?.backingScaleFactor)
        let crop = NSRect(
            x: 0, y: 0,
            width: 4 * cell.width, height: 2 * cell.height)
        let pixels = try renderedTerminal(crop: crop, scale: scale)
        let width = pixels.pixelsWide / 4
        let height = pixels.pixelsHigh / 2
        return try (0..<4).map { column in
            let x = column * width + width / 2
            let mark = try #require(pixels.colorAt(x: x, y: height + height / 2))
            let red = mark.redComponent
            let green = mark.greenComponent
            try #require(column.isMultiple(of: 2) ? red > green : green > red)
            // Sample the background above the glyph ink.
            return try #require(pixels.colorAt(x: x, y: 1))
        }
    }

    fileprivate func expectAccessibleMiddle(text: String, columns: Int, cell: CGSize) throws {
        let window = try #require(self.window)
        let expected = NSRange(location: 1, length: text.utf16.count)
        #expect(accessibilitySelectedTextRange() == expected)
        // Canonically equivalent text can still disagree with the reported UTF-16 range.
        let selected = try #require(accessibilitySelectedText())
        #expect(Array(selected.utf16) == Array(text.utf16))
        let rect = NSRect(
            x: cell.width, y: 0,
            width: CGFloat(columns) * cell.width, height: cell.height)
        let screen = window.convertToScreen(convert(rect, to: nil))
        let frame = accessibilityFrame(for: expected)
        #expect(abs(frame.midX - screen.midX) < 1 && abs(frame.midY - screen.midY) < 1)
        #expect(abs(frame.width - screen.width) < 1 && abs(frame.height - screen.height) < 1)
        let hits =
            [NSRange(location: 0, length: 1)]
            + Array(repeating: expected, count: columns)
            + [NSRange(location: NSMaxRange(expected), length: 1)]
        for (column, range) in hits.enumerated() {
            let x = screen.minX + (CGFloat(column) - 0.5) * cell.width
            let point = NSPoint(x: x, y: screen.midY)
            #expect(accessibilityRange(for: point) == range)
        }
    }

    fileprivate func expectSelectionStopped(
        _ selected: (row: Int, text: String), board: NSPasteboard
    ) async throws {
        let copied = board.changeCount
        await drainTerminalCallbacks()
        #expect(board.changeCount == copied)
        #expect(board.string(forType: .string) == selected.text)
        #expect(try firstHistoryRow(in: self) == selected.row)
        expectSelectedHistory(selected.text)
    }

    fileprivate func expectSelectedHistory(_ text: String) {
        let range = NSRange(location: 0, length: text.utf16.count)
        #expect(selectedPlainText == text)
        #expect(accessibilitySelectedText() == text)
        #expect(accessibilitySelectedTextRange() == range)
        #expect(accessibilityString(for: range) == text)
    }
}

extension AppFixture {
    func expectFreshCopy(_ text: String, in window: NSWindow, board: NSPasteboard) throws {
        let previous = board.changeCount
        try copyThroughMenu(in: window)
        #expect(board.changeCount > previous)
        let copied = try #require(board.string(forType: .string))
        // String equality accepts canonical equivalents. Copy must preserve the input sequence.
        #expect(Array(copied.utf8) == Array(text.utf8))
    }
}

@MainActor
private func firstHistoryRow(in pane: PrismTerminalView) throws -> Int {
    let row = try #require(pane.visibleRowsText(0..<1).first)
    let number = try #require(row.split(separator: " ").dropFirst().first)
    return try #require(Int(number))
}
