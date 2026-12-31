// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func findPreviousWrapsToTheExactCellOnTheLastScreenRow() async throws {
        // Cursor movement puts a Prepend character and its following letter in separate cells.
        let script = "printf '\\033[999;1H\u{d4e}\\033[999;2Hq AB🙂B'; IFS= read -r line"
        let (app, terminal, board) = try openCopyTerminal(script)
        let rows = terminal.terminalDimensions.rows
        let line = "\u{d4e}q AB🙂B"
        try await eventually(terminal.visibleRowsText((rows - 1)..<rows), equals: [line])
        let value = try #require(terminal.accessibleOutput)
        let row = (value as NSString).range(of: line)
        try #require(row.location != NSNotFound)
        let field = try enterFindQuery("B", in: terminal, app: app)
        let first = (line as NSString).range(of: "B")
        let last = (line as NSString).range(of: "B", options: .backwards)
        terminal.expectSelectedCells("B", at: row.location + first.location)
        try chooseFindItem("Find Previous", in: field)
        terminal.expectSelectedCells("B", at: row.location + last.location)
        try chooseFindItem("Find Next", in: field)
        terminal.expectSelectedCells("B", at: row.location + first.location)
        try chooseFindItem("Find Previous", in: field)
        terminal.expectSelectedCells("B", at: row.location + last.location)
        try closeFindAndCopy("B", field: field, app: app, board: board)
    }

    @Test(arguments: ["a", "界"])
    func findAndCopySkipOnlyTheSpacerBeforeAWrappedWideCharacter(_ last: String) async throws {
        let (app, terminal, board) = try openCopyTerminal(
            #"/bin/stty -echo || exit 1; printf 'ready'; IFS= read -r text; printf '\r\033[2K%s' "$text"; IFS= read -r line"#
        )
        try await eventually(terminal.visibleRowsText(0..<1), equals: ["ready"])
        let target = last + "界next"
        let padding = String(repeating: "x", count: terminal.terminalDimensions.cols - 2)
        terminal.send(txt: padding + target + "\n")
        try await eventually(terminal.visibleRowsText(1..<2), equals: ["界next"])
        #expect(terminal.accessibleOutput == padding + target)
        let field = try enterFindQuery(target, in: terminal, app: app)
        terminal.expectSelectedCells(target, at: padding.utf16.count)
        try closeFindAndCopy(target, field: field, app: app, board: board)
    }

    private func closeFindAndCopy(
        _ text: String, field: NSSearchField, app: AppFixture, board: NSPasteboard
    ) throws {
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(terminal.window)
        let editor = try #require(field.currentEditor())
        let selection = terminal.accessibilitySelectedTextRange()
        try app.type(.escape, in: editor)
        #expect(window.firstResponder === terminal)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
        #expect(terminal.accessibilitySelectedTextRange() == selection)
        #expect(terminal.accessibilitySelectedText() == text)
        try app.expectFreshCopy(text, in: window, board: board)
    }

    // The two grids look alike. Only the explicit CRLF belongs in the selected text.
    @Test(arguments: [false, true])
    func selectionAcrossRowsKeepsOnlyExplicitLineBreaks(explicitBreak: Bool) async throws {
        let (app, terminal, board) = try PrismDragFixture.launchWithMenu(
            shellFixture(rowBoundaryScript(explicitBreak: explicitBreak)))
        let window = try #require(terminal.window)
        window.makeKeyAndOrderFront(nil)
        try #require(terminal.clipboard === board)
        try #require(board.setString("untouched", forType: .string))
        let previous = board.changeCount
        let padding = try await terminal.fillFirstRow()
        let expected = explicitBreak ? "D\nE" : "DE"
        let export = terminal.session.scrollbackExportData()
        #expect(export.starts(with: (padding + expected + "F\n").utf8))
        try terminal.dragAcrossRows(expected: expected, offset: padding.utf16.count)
        try #require(board.changeCount == previous)
        try #require(window.firstResponder === terminal)
        try app.expectFreshCopy(expected, in: window, board: board)
    }

    private func rowBoundaryScript(explicitBreak: Bool) -> String {
        let separator = explicitBreak ? #"\r\n"# : ""
        return #"""
            /bin/stty -echo -onlcr || exit 1
            printf 'ready'
            IFS= read -r line
            printf '\r\033[2K%sD\#(separator)EF\r\n' "$line"
            printf '\033[48;2;255;0;0m \033[48;2;0;255;0m \033[0m'
            printf '\033[%sG\033[48;2;0;255;0m \033[48;2;255;0;0m \033[0m\r\n' "${#line}"
            printf 'done'
            IFS= read -r waiting
            """#
    }
}

extension PrismTerminalView {
    fileprivate func expectSelectedCells(_ text: String, at offset: Int) {
        let expected = NSRange(location: offset, length: text.utf16.count)
        #expect(accessibilitySelectedTextRange() == expected)
        #expect(accessibilityString(for: expected) == text)
        #expect(accessibilitySelectedText() == text)
        #expect(selectedPlainText == text)
    }

    fileprivate func fillFirstRow() async throws -> String {
        try await eventually(visibleRowsText(0..<1), equals: ["ready"])
        let columns = terminalDimensions.cols
        try #require(columns >= 5 && terminalDimensions.rows >= 4)
        let padding = String(repeating: "x", count: columns - 1)
        send(txt: padding + "\n")
        try await eventually(visibleRowsText(3..<4), equals: ["done"])
        try #require(visibleRowsText(0..<2) == [padding + "D", "EF"])
        return padding
    }

    fileprivate func dragAcrossRows(expected: String, offset: Int) throws {
        let window = try #require(self.window)
        let cell = try selectionCellSize()
        func center(_ column: Int, _ row: Int) -> NSPoint {
            NSPoint(
                x: (CGFloat(column) + 0.5) * cell.width,
                y: (CGFloat(row) + 0.5) * cell.height)
        }
        let before = try boundarySamples(cell: cell)
        try dragSelection(
            from: NSPoint(x: CGFloat(offset) * cell.width + 1, y: cell.height / 2),
            to: NSPoint(x: cell.width - 1, y: 1.5 * cell.height))
        let after = try boundarySamples(cell: cell)
        try #require(before.count == after.count)
        #expect(before.indices.filter { before[$0] != after[$0] } == [offset, offset + 1])
        expectSelectedCells(expected, at: offset)
        let next = offset + expected.utf16.count - 1
        for (point, index) in [(center(offset, 0), offset), (center(0, 1), next)] {
            let screen = window.convertPoint(toScreen: convert(point, to: nil))
            let character = NSRange(location: index, length: 1)
            #expect(accessibilityRange(for: screen) == character)
            let frame = accessibilityFrame(for: character)
            #expect(abs(frame.midX - screen.x) < 1 && abs(frame.midY - screen.y) < 1)
            #expect(abs(frame.width - cell.width) < 1 && abs(frame.height - cell.height) < 1)
        }
    }

    fileprivate func boundarySamples(cell: CGSize) throws -> [NSColor] {
        let scale = try #require(window?.backingScaleFactor)
        let columns = terminalDimensions.cols
        let crop = NSRect(
            x: 0, y: 0,
            width: CGFloat(columns) * cell.width, height: 3 * cell.height)
        let pixels = try renderedTerminal(crop: crop, scale: scale)
        let width = CGFloat(pixels.pixelsWide) / CGFloat(columns)
        let height = pixels.pixelsHigh / 3
        // Independent red/green markers under both ends verify the sample coordinates.
        for column in [0, 1, columns - 2, columns - 1] {
            let mark = try #require(
                pixels.colorAt(x: Int((CGFloat(column) + 0.5) * width), y: 2 * height + height / 2))
            let red = column == 0 || column == columns - 1
            try #require(
                red
                    ? mark.redComponent > mark.greenComponent
                    : mark.greenComponent > mark.redComponent)
        }
        return try (0..<(2 * columns)).map { index in
            let x = Int((CGFloat(index % columns) + 0.5) * width)
            return try #require(pixels.colorAt(x: x, y: index / columns * height + 1))
        }
    }
}
