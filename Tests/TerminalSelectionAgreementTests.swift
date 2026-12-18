import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    // The two samples reverse the relationship between occupied columns and UTF-16 length.
    @Test(arguments: [("界", 2), ("e\u{301}", 1)])
    func nativeSelectionAgreesWithAccessibleTextAndCopy(_ text: String, _ columns: Int) async throws
    {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let app = AppFixture(selectionFixture(text)) {
            SwiftTermSession(frame: $0, clipboardPasteboard: board)
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        let window = try #require(controller.window)
        window.makeKeyAndOrderFront(nil)
        try terminal.setUseMetal(false)
        try await waitFor("the selection fixture") {
            terminal.visibleRowsText(2..<3) == ["ready"]
        }
        try #require(terminal.selectionPasteboard === board)
        try #require(board.setString("untouched", forType: .string))
        let previous = board.changeCount
        try checkSelection(text, columns: columns, in: terminal)
        #expect(board.changeCount == previous)
        #expect(board.string(forType: .string) == "untouched")
        try #require(window.firstResponder === terminal)
        try expectFreshCopy(text, in: window, app: app, board: board)
    }

    @Test(arguments: [false, true])
    func selectionAfterExitKeepsTheResultReady(mouseReporting: Bool) async throws {
        let mode = mouseReporting ? #"\033[?1003h"# : ""
        let script = #"printf '\#(mode)\033]7501;state=done\007xresult!\n'; exit 0"#
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let app = AppFixture(shellFixture(script)) {
            SwiftTermSession(frame: $0, clipboardPasteboard: board)
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        let window = try #require(controller.window)
        try await waitFor("the exited shell's result") {
            window.title == "Moon Rabbit — Shell exited" && window.subtitle == "Result Ready"
        }
        let episode = try #require(controller.activePane.attentionEpisodes[.resultReady])
        try #require(terminal.visibleRowsText(0..<1) == ["xresult!"])
        try #require(terminal.currentMouseMode == (mouseReporting ? .anyEvent : .off))
        try #require(terminal.selectionPasteboard === board)
        try dragMiddle(6, in: terminal, cell: #require(terminal.cellDimension))
        #expect(controller.activePane.attentionEpisodes[.resultReady] == episode)
        #expect(terminal.accessibilitySelectedText() == "result")
        try expectFreshCopy("result", in: window, app: app, board: board)
        await drainTerminalCallbacks()
        #expect(controller.activePane.attentionEpisodes[.resultReady] == episode)
        #expect(window.subtitle == "Result Ready")
    }

    private func selectionFixture(_ text: String) -> ShellLaunchPlan {
        let ruler = #"\033[48;2;255;0;0m \033[48;2;0;255;0m "#
        return shellFixture(
            "printf 'A\(text)B\\n\(ruler)\(ruler)\\033[0m\\nready'; IFS= read -r line")
    }

    private func checkSelection(
        _ text: String, columns: Int, in terminal: LocalProcessTerminalView
    ) throws {
        let cell = try #require(terminal.cellDimension)
        let before = try selectionSamples(in: terminal, cell: cell)
        try dragMiddle(columns, in: terminal, cell: cell)
        let after = try selectionSamples(in: terminal, cell: cell)
        let changed = before.indices.filter { before[$0] != after[$0] }
        #expect(changed == Array(1...columns))
        try expectAccessibleMiddle(in: terminal, text: text, columns: columns, cell: cell)
    }

    private func dragMiddle(_ cells: Int, in view: LocalProcessTerminalView, cell: CGSize) throws {
        let y = view.bounds.maxY - cell.height / 2
        try view.dragSelection(
            from: NSPoint(x: 1.5 * cell.width, y: y),
            to: NSPoint(x: (CGFloat(cells) + 1.5) * cell.width, y: y))
    }

    func expectFreshCopy(
        _ text: String, in window: NSWindow, app: AppFixture, board: NSPasteboard
    ) throws {
        let previous = board.changeCount
        try copyThroughMenu(in: window, app: app)
        #expect(board.changeCount > previous)
        let copied = try #require(board.string(forType: .string))
        // String equality accepts canonical equivalents. Copy must preserve the input sequence.
        #expect(Array(copied.utf8) == Array(text.utf8))
    }

    // Draw the first two rows at backing resolution. The second row marks four
    // alternating red and green cells independently of the accessibility API.
    private func selectionSamples(
        in terminal: LocalProcessTerminalView, cell: CGSize
    ) throws -> [NSColor] {
        let state = try #require(terminal.captureFrameViewState())
        _ = terminal.prepareFrame(viewState: state)
        let scale = try #require(terminal.window?.backingScaleFactor)
        let crop = NSRect(
            x: 0, y: terminal.bounds.maxY - 2 * cell.height,
            width: 4 * cell.width, height: 2 * cell.height)
        let pixels = try renderedTerminal(terminal, crop: crop, scale: scale)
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

    private func expectAccessibleMiddle(
        in terminal: LocalProcessTerminalView, text: String, columns: Int, cell: CGSize
    ) throws {
        let window = try #require(terminal.window)
        let expected = NSRange(location: 1, length: text.utf16.count)
        #expect(terminal.accessibilitySelectedTextRange() == expected)
        // Canonically equivalent text can still disagree with the reported UTF-16 range.
        let selected = try #require(terminal.accessibilitySelectedText())
        #expect(Array(selected.utf16) == Array(text.utf16))
        let rect = NSRect(
            x: cell.width, y: terminal.bounds.maxY - cell.height,
            width: CGFloat(columns) * cell.width, height: cell.height)
        let screen = window.convertToScreen(terminal.convert(rect, to: nil))
        #expect(terminal.accessibilityFrame(for: expected) == screen)
        let hits =
            [NSRange(location: 0, length: 1)]
            + Array(repeating: expected, count: columns)
            + [NSRange(location: NSMaxRange(expected), length: 1)]
        for (column, range) in hits.enumerated() {
            let x = screen.minX + (CGFloat(column) - 0.5) * cell.width
            let point = NSPoint(x: x, y: screen.midY)
            #expect(terminal.accessibilityRange(for: point) == range)
        }
    }
}

extension TerminalWindowTests {
    @Test
    func heldEdgeSelectionKeepsVisibleHistoryAccessibleUntilCopy() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let script = "/usr/bin/jot -w 'row %d 界' 200; printf 'ready'; IFS= read -r line"
        let app = AppFixture(shellFixture(script)) {
            SwiftTermSession(frame: $0, clipboardPasteboard: board)
        }
        defer { app.close() }
        let pane = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(pane.window)
        try await waitFor("the numbered rows to scroll") {
            (pane.accessibilityValue() as? String)?.hasSuffix("ready") == true
        }
        try #require(pane.selectionPasteboard === board)
        let before = board.changeCount
        let selected = try extendSelectionIntoHistory(in: pane, board: board)
        #expect(try firstHistoryRow(in: pane) == selected.row)
        expectSelectedHistory(selected.text, in: pane)
        #expect(board.changeCount == before)
        #expect(window.firstResponder === pane)
        try expectFreshCopy(selected.text, in: window, app: app, board: board)
        try await expectSelectionStopped(selected, in: pane, board: board)
    }

    private func expectSelectionStopped(
        _ selected: (row: Int, text: String), in pane: LocalProcessTerminalView,
        board: NSPasteboard
    ) async throws {
        let copied = board.changeCount
        await drainTerminalCallbacks()
        try verifyStationaryHistory(selected, in: pane)
        #expect(board.changeCount == copied)
        #expect(board.string(forType: .string) == selected.text)
    }

    private func verifyStationaryHistory(
        _ selected: (row: Int, text: String), in pane: LocalProcessTerminalView
    ) throws {
        // Keep processing the same run-loop mode for two more 50 ms scroll intervals.
        let deadline = ContinuousClock.now + .milliseconds(120)
        while ContinuousClock.now < deadline {
            RunLoop.current.run(mode: .eventTracking, before: Date(timeIntervalSinceNow: 0.01))
        }
        #expect(try firstHistoryRow(in: pane) == selected.row)
        expectSelectedHistory(selected.text, in: pane)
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
            let dragged = try self.firstHistoryRow(in: pane)
            try #require(dragged > 2)
            let first = try self.waitForSelectionScroll(in: pane, before: dragged, anchor: anchor)
            let second = try self.waitForSelectionScroll(
                in: pane, before: first.row, anchor: anchor)
            #expect(board.changeCount == before)
            return second
        }
    }

    private func firstHistoryRow(in pane: LocalProcessTerminalView) throws -> Int {
        let row = try #require(pane.visibleRowsText(0..<1).first)
        let number = try #require(row.split(separator: " ").dropFirst().first)
        return try #require(Int(number))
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
                expectSelectedHistory(text, in: pane)
                return (index, text)
            }
        }
        throw WaitFailure.timeout("selection autoscroll in event tracking mode")
    }

    private func expectSelectedHistory(_ text: String, in pane: LocalProcessTerminalView) {
        let range = NSRange(location: 0, length: text.utf16.count)
        #expect(pane.getSelection() == text)
        #expect(pane.accessibilitySelectedText() == text)
        #expect(pane.accessibilitySelectedTextRange() == range)
        #expect(pane.accessibilityString(for: range) == text)
    }
}
