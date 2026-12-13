// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func findPreviousWrapsToTheExactCellOnTheLastScreenRow() async throws {
        // Cursor movement puts a Prepend character and its following letter in separate cells.
        let script = "printf '\\033[999;1H\u{d4e}\\033[999;2Hq AB🙂B'; IFS= read -r line"
        let fixture = FindCellFixture(script)
        defer { fixture.close() }
        let terminal = try fixture.terminal()
        let rows = terminal.terminalDimensions.rows
        let line = "\u{d4e}q AB🙂B"
        try await waitFor("the last screen row") {
            terminal.visibleRowsText((rows - 1)..<rows) == [line]
        }
        let value = try #require(terminal.accessibilityValue() as? String)
        let row = (value as NSString).range(of: line)
        try #require(row.location != NSNotFound)
        let field = try enterFindQuery("B", in: terminal, app: fixture.app)
        let first = (line as NSString).range(of: "B")
        let last = (line as NSString).range(of: "B", options: .backwards)
        expectSelectedCells("B", at: row.location + first.location, in: terminal)
        try chooseFindItem("Find Previous", in: field)
        expectSelectedCells("B", at: row.location + last.location, in: terminal)
        #expect(terminal.searchMatchSummary("B").index == 2)
        try closeFindAndCopy("B", field: field, in: fixture)
    }

    @Test(arguments: ["a", "界"])
    func findAndCopySkipOnlyTheSpacerBeforeAWrappedWideCharacter(_ last: String) async throws {
        let fixture = FindCellFixture(
            #"/bin/stty -echo || exit 1; printf 'ready'; IFS= read -r text; printf '\r\033[2K%s' "$text"; IFS= read -r line"#
        )
        defer { fixture.close() }
        let terminal = try fixture.terminal()
        try await waitFor("the shell to accept the line") {
            terminal.visibleRowsText(0..<1) == ["ready"]
        }
        let target = last + "界next"
        let padding = String(repeating: "x", count: terminal.terminalDimensions.cols - 2)
        terminal.send(txt: padding + target + "\n")
        try await waitFor("the wide cell to wrap") {
            terminal.visibleRowsText(1..<2) == ["界next"]
        }
        #expect(terminal.accessibilityValue() as? String == padding + target)
        let field = try enterFindQuery(target, in: terminal, app: fixture.app)
        expectSelectedCells(target, at: padding.utf16.count, in: terminal)
        try closeFindAndCopy(target, field: field, in: fixture)
    }

    private func expectSelectedCells(
        _ text: String, at offset: Int, in terminal: LocalProcessTerminalView
    ) {
        let expected = NSRange(location: offset, length: text.utf16.count)
        #expect(terminal.accessibilitySelectedTextRange() == expected)
        #expect(terminal.accessibilityString(for: expected) == text)
        #expect(terminal.accessibilitySelectedText() == text)
        #expect(terminal.getSelection() == text)
    }

    private func closeFindAndCopy(
        _ text: String, field: NSSearchField, in fixture: FindCellFixture
    ) throws {
        let terminal = try fixture.terminal()
        let window = try #require(terminal.window)
        let editor = try #require(field.currentEditor())
        let selection = terminal.accessibilitySelectedTextRange()
        try fixture.app.type("\u{1B}", keyCode: UInt16(kVK_Escape), in: editor)
        #expect(window.firstResponder === terminal)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
        #expect(terminal.accessibilitySelectedTextRange() == selection)
        #expect(terminal.accessibilitySelectedText() == text)
        try expectFreshCopy(text, in: window, app: fixture.app, board: fixture.board)
    }
}

extension TerminalWindowTests {
    // The two grids look alike. Only the explicit CRLF belongs in the selected text.
    @Test(arguments: [false, true])
    func selectionAcrossRowsKeepsOnlyExplicitLineBreaks(explicitBreak: Bool) async throws {
        let fixture = FindCellFixture(rowBoundaryScript(explicitBreak: explicitBreak))
        defer { fixture.close() }
        let terminal = try fixture.terminal()
        let window = try #require(terminal.window)
        window.makeKeyAndOrderFront(nil)
        try terminal.setUseMetal(false)
        try #require(terminal.selectionPasteboard === fixture.board)
        try #require(fixture.board.setString("untouched", forType: .string))
        let previous = fixture.board.changeCount
        let padding = try await fillFirstRow(in: terminal)
        let expected = explicitBreak ? "D\nE" : "DE"
        let controller = try #require(fixture.app.delegate.controllers.first)
        let export = controller.activePane.session.scrollbackExportData()
        #expect(export.starts(with: (padding + expected + "F\n").utf8))
        try dragAcrossRows(in: terminal, expected: expected, offset: padding.utf16.count)
        try #require(fixture.board.changeCount == previous)
        try #require(window.firstResponder === terminal)
        try expectFreshCopy(expected, in: window, app: fixture.app, board: fixture.board)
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

    private func fillFirstRow(in terminal: LocalProcessTerminalView) async throws -> String {
        try await waitFor("the shell to accept the padding") {
            terminal.visibleRowsText(0..<1) == ["ready"]
        }
        let columns = terminal.terminalDimensions.cols
        try #require(columns >= 5 && terminal.terminalDimensions.rows >= 4)
        let padding = String(repeating: "x", count: columns - 1)
        terminal.send(txt: padding + "\n")
        try await waitFor("the row boundary and color markers") {
            terminal.visibleRowsText(3..<4) == ["done"]
        }
        try #require(terminal.visibleRowsText(0..<2) == [padding + "D", "EF"])
        return padding
    }

    private func dragAcrossRows(
        in terminal: LocalProcessTerminalView, expected: String, offset: Int
    ) throws {
        let window = try #require(terminal.window)
        let cell = try #require(terminal.cellDimension)
        func center(_ column: Int, _ row: Int) -> NSPoint {
            NSPoint(
                x: (CGFloat(column) + 0.5) * cell.width,
                y: terminal.bounds.maxY - (CGFloat(row) + 0.5) * cell.height)
        }
        let before = try boundarySamples(in: terminal, cell: cell)
        try terminal.dragSelection(from: center(offset, 0), to: center(1, 1))
        let after = try boundarySamples(in: terminal, cell: cell)
        try #require(before.count == after.count)
        #expect(before.indices.filter { before[$0] != after[$0] } == [offset, offset + 1])
        expectSelectedCells(expected, at: offset, in: terminal)
        let next = offset + expected.utf16.count - 1
        for (point, index) in [(center(offset, 0), offset), (center(0, 1), next)] {
            let screen = window.convertPoint(toScreen: terminal.convert(point, to: nil))
            let character = NSRange(location: index, length: 1)
            #expect(terminal.accessibilityRange(for: screen) == character)
            let frame = terminal.accessibilityFrame(for: character)
            #expect(frame.midX == screen.x && frame.midY == screen.y && frame.size == cell)
        }
    }

    private func boundarySamples(in terminal: LocalProcessTerminalView, cell: CGSize) throws
        -> [NSColor]
    {
        let state = try #require(terminal.captureFrameViewState())
        _ = terminal.prepareFrame(viewState: state)
        let scale = try #require(terminal.window?.backingScaleFactor)
        let columns = terminal.terminalDimensions.cols
        let crop = NSRect(
            x: 0, y: terminal.bounds.maxY - 3 * cell.height,
            width: CGFloat(columns) * cell.width, height: 3 * cell.height)
        let pixels = try renderedTerminal(terminal, crop: crop, scale: scale)
        let width = pixels.pixelsWide / columns
        let height = pixels.pixelsHigh / 3
        // Independent red/green markers under both ends verify the sample coordinates.
        for column in [0, 1, columns - 2, columns - 1] {
            let mark = try #require(
                pixels.colorAt(x: column * width + width / 2, y: 2 * height + height / 2))
            let red = column == 0 || column == columns - 1
            try #require(
                red
                    ? mark.redComponent > mark.greenComponent
                    : mark.greenComponent > mark.redComponent)
        }
        return try (0..<(2 * columns)).map { index in
            let x = index % columns * width + width / 2
            return try #require(pixels.colorAt(x: x, y: index / columns * height + 1))
        }
    }
}

@MainActor
private struct FindCellFixture {
    let app: AppFixture
    let board = NSPasteboard.withUniqueName()

    init(_ script: String) {
        app = AppFixture(shellFixture(script)) { [board] in
            SwiftTermSession(frame: $0, clipboardPasteboard: board)
        }
    }

    func terminal() throws -> LocalProcessTerminalView {
        try #require(app.delegate.controllers.first?.terminal)
    }

    func close() {
        app.close()
        board.releaseGlobally()
    }
}
