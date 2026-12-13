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

@MainActor
private struct FindCellFixture {
    let app: AppFixture
    let board = NSPasteboard.withUniqueName()
    let find = NSPasteboard.withUniqueName()

    init(_ script: String) {
        app = AppFixture(shellFixture(script)) { [board] in
            SwiftTermSession(frame: $0, clipboardPasteboard: board)
        }
        app.delegate.controllers.first?.terminal.findPasteboard = find
    }

    func terminal() throws -> LocalProcessTerminalView {
        try #require(app.delegate.controllers.first?.terminal)
    }

    func close() {
        app.close()
        find.releaseGlobally()
        board.releaseGlobally()
    }
}
