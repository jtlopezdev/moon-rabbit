@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    // The two samples reverse the relationship between occupied columns and UTF-16 length.
    @Test(arguments: [("界", 2), ("e\u{301}", 1)])
    func nativeSelectionAgreesWithAccessibleTextAndCopy(_ text: String, _ columns: Int) async throws
    {
        let board = privatePasteboard()
        let (app, controller) = try AppFixture(selectionFixture(text), board: board)
            .openController()
        let terminal = controller.terminal
        let window = try #require(controller.window)
        window.makeKeyAndOrderFront(nil)
        try terminal.setUseMetal(false)
        try await eventually(terminal.visibleRowsText(2..<3), equals: ["ready"])
        try #require(terminal.selectionPasteboard === board)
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
        let mode = mouseReporting ? #"\033[?1003h"# : ""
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
        try #require(terminal.currentMouseMode == (mouseReporting ? .anyEvent : .off))
        try #require(terminal.selectionPasteboard === board)
        try terminal.dragMiddle(6, cell: #require(terminal.cellDimension))
        #expect(controller.activePane.attentionEpisodes[.resultReady] == episode)
        #expect(terminal.accessibilitySelectedText() == "result")
        try app.expectFreshCopy("result", in: window, board: board)
        await drainTerminalCallbacks()
        #expect(controller.activePane.attentionEpisodes[.resultReady] == episode)
        #expect(window.subtitle == "Result Ready")
    }

    private func selectionFixture(_ text: String) -> ShellLaunchPlan {
        let ruler = #"\033[48;2;255;0;0m \033[48;2;0;255;0m "#
        return shellFixture(
            "printf 'A\(text)B\\n\(ruler)\(ruler)\\033[0m\\nready'; IFS= read -r line")
    }

    @Test
    func heldEdgeSelectionKeepsVisibleHistoryAccessibleUntilCopy() async throws {
        let script = "/usr/bin/jot -w 'row %d 界' 200; printf 'ready'; IFS= read -r line"
        let (app, pane, board) = try openCopyTerminal(script)
        let window = try #require(pane.window)
        try await eventually((pane.accessibilityValue() as? String)?.hasSuffix("ready") == true)
        try #require(pane.selectionPasteboard === board)
        let before = board.changeCount
        let selected = try extendSelectionIntoHistory(in: pane, board: board)
        #expect(try firstHistoryRow(in: pane) == selected.row)
        pane.expectSelectedHistory(selected.text)
        #expect(board.changeCount == before)
        #expect(window.firstResponder === pane)
        try app.expectFreshCopy(selected.text, in: window, board: board)
        try await pane.expectSelectionStopped(selected, board: board)
    }

    private func extendSelectionIntoHistory(
        in pane: LocalProcessTerminalView, board: NSPasteboard
    ) throws -> (row: Int, text: String) {
        let cell = try #require(pane.cellDimension)
        let start = NSPoint(x: 4.5 * cell.width, y: pane.bounds.maxY - 3.5 * cell.height)
        let top = NSPoint(x: 0.5 * cell.width, y: pane.bounds.maxY - 0.5 * cell.height)
        let anchor = try firstHistoryRow(in: pane) + 3
        let before = board.changeCount
        return try pane.dragSelection(from: start, to: top) {
            let dragged = try firstHistoryRow(in: pane)
            try #require(dragged > 2)
            let first = try self.waitForSelectionScroll(in: pane, before: dragged, anchor: anchor)
            let second = try self.waitForSelectionScroll(
                in: pane, before: first.row, anchor: anchor)
            #expect(board.changeCount == before)
            return second
        }
    }

    private func waitForSelectionScroll(
        in pane: LocalProcessTerminalView, before first: Int, anchor: Int
    ) throws -> (row: Int, text: String) {
        let deadline = ContinuousClock.now + .seconds(3)
        // No more pointer events. Only a tracking-mode timer can extend the selection.
        while ContinuousClock.now < deadline {
            RunLoop.current.run(mode: .eventTracking, before: Date(timeIntervalSinceNow: 0.01))
            let index = try firstHistoryRow(in: pane)
            if index < first {
                let text = (index..<anchor).map { "row \($0) 界\n" }.joined() + "row "
                pane.expectSelectedHistory(text)
                return (index, text)
            }
        }
        throw WaitFailure.timeout("selection autoscroll in event tracking mode")
    }
}

extension LocalProcessTerminalView {
    fileprivate func checkSelection(_ text: String, columns: Int) throws {
        let cell = try #require(cellDimension)
        let before = try selectionSamples(cell: cell)
        try dragMiddle(columns, cell: cell)
        let after = try selectionSamples(cell: cell)
        let changed = before.indices.filter { before[$0] != after[$0] }
        #expect(changed == Array(1...columns))
        try expectAccessibleMiddle(text: text, columns: columns, cell: cell)
    }

    fileprivate func dragMiddle(_ cells: Int, cell: CGSize) throws {
        let y = bounds.maxY - cell.height / 2
        try dragSelection(
            from: NSPoint(x: 1.5 * cell.width, y: y),
            to: NSPoint(x: (CGFloat(cells) + 1.5) * cell.width, y: y))
    }

    // Draw the first two rows at backing resolution. The second row marks four
    // alternating red and green cells independently of the accessibility API.
    fileprivate func selectionSamples(cell: CGSize) throws -> [NSColor] {
        let state = try #require(captureFrameViewState())
        _ = prepareFrame(viewState: state)
        let scale = try #require(window?.backingScaleFactor)
        let crop = NSRect(
            x: 0, y: bounds.maxY - 2 * cell.height,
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
            x: cell.width, y: bounds.maxY - cell.height,
            width: CGFloat(columns) * cell.width, height: cell.height)
        let screen = window.convertToScreen(convert(rect, to: nil))
        #expect(accessibilityFrame(for: expected) == screen)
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
        try verifyStationaryHistory(selected)
        #expect(board.changeCount == copied)
        #expect(board.string(forType: .string) == selected.text)
    }

    fileprivate func verifyStationaryHistory(_ selected: (row: Int, text: String)) throws {
        // Keep processing the same run-loop mode for two more 50 ms scroll intervals.
        let deadline = ContinuousClock.now + .milliseconds(120)
        while ContinuousClock.now < deadline {
            RunLoop.current.run(mode: .eventTracking, before: Date(timeIntervalSinceNow: 0.01))
        }
        #expect(try firstHistoryRow(in: self) == selected.row)
        expectSelectedHistory(selected.text)
    }

    fileprivate func expectSelectedHistory(_ text: String) {
        let range = NSRange(location: 0, length: text.utf16.count)
        #expect(getSelection() == text)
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
private func firstHistoryRow(in pane: LocalProcessTerminalView) throws -> Int {
    let row = try #require(pane.visibleRowsText(0..<1).first)
    let number = try #require(row.split(separator: " ").dropFirst().first)
    return try #require(Int(number))
}
