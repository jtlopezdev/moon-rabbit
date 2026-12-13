// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func accessibilityFollowsInPlaceRedrawsAndReturnsToThePrompt() async throws {
        let app = AppFixture(shellFixture(redrawScript))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        try await expectTable(in: terminal, counts: (1, 2), inverseRow: nil)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: terminal)
        try await expectTable(in: terminal, counts: (3, 2), inverseRow: 1)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: terminal)
        try await expectTable(in: terminal, counts: (3, 4), inverseRow: 2)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: terminal)
        try await waitFor("the normal screen to return") { terminal.window?.title == "Prompt" }
        #expect(terminal.terminalContentSnapshot(region: .viewport)?.bufferKind == .normal)
        #expect(terminal.accessibilityValue() as? String == "ready> ")
        #expect(terminal.accessibilityInsertionPointLineNumber() == 0)
        #expect(terminal.accessibilitySelectedTextRange() == NSRange(location: 7, length: 0))
        try app.type("x", keyCode: UInt16(kVK_ANSI_X), in: terminal)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: terminal)
        try await waitFor("input to reach the restored shell") {
            terminal.accessibilityValue() as? String == "ready> received x"
        }
    }

    private func expectTable(
        in terminal: LocalProcessTerminalView, counts: (Int, Int), inverseRow: Int?
    ) async throws {
        let stage = inverseRow ?? 0
        try await waitFor("redraw \(stage)") { terminal.window?.title == "Table \(stage)" }
        let viewport = try #require(terminal.terminalContentSnapshot(region: .viewport))
        let rows = ["Name    Count", "alpha   \(counts.0)", "beta    \(counts.1)"]
        #expect(viewport.bufferKind == .alt)
        try #require(viewport.rows.prefix(rows.count).map(\.text) == rows)
        #expect(terminal.accessibilityValue() as? String == rows.joined(separator: "\n"))
        #expect(
            terminal.accessibilityInsertionPointLineNumber() == (inverseRow == nil ? 2 : NSNotFound)
        )
        #expect(terminal.accessibilitySelectedText() == nil)
        let firstColumn = try countColumnFrame(in: terminal, line: 0)
        for (index, text) in rows.enumerated() {
            let cells = viewport.rows[index].cells.prefix(text.count)
            #expect(
                cells.allSatisfy { $0.attribute.style.contains(.inverse) == (index == inverseRow) })
            let line = terminal.accessibilityRange(forLine: index)
            let expected = text + (index == rows.count - 1 ? "" : "\n")
            #expect(terminal.accessibilityString(for: line) == expected)
            let frame = try countColumnFrame(in: terminal, line: index)
            #expect(abs(frame.minX - firstColumn.minX) < 0.01)
            #expect(abs(frame.maxY - firstColumn.maxY + CGFloat(index) * frame.height) < 0.01)
        }
    }

    private func countColumnFrame(in terminal: NSView, line: Int) throws -> NSRect {
        let range = terminal.accessibilityRange(forLine: line)
        try #require(range.location != NSNotFound && range.length > 8)
        let cell = NSRange(location: range.location + 8, length: 1)
        let frame = terminal.accessibilityFrame(for: cell)
        try #require(!frame.isEmpty && terminal.accessibilityFrame().contains(frame))
        #expect(terminal.accessibilityRange(for: NSPoint(x: frame.midX, y: frame.midY)) == cell)
        return frame
    }

    // Each title is a barrier after the last cell update, independent of the AX text under test.
    private var redrawScript: String {
        #"""
        /bin/stty -echo || exit 1
        printf 'ready> \033[?1049h\033[2J\033[HName    Count\nalpha   1\nbeta    2\033]0;Table 0\007'
        IFS= read -r line
        printf '\033[?25l\033[2;1H\033[7malpha   3\033[0m\033]0;Table 1\007'
        IFS= read -r line
        printf '\033[2;1Halpha   3\033[3;1H\033[7mbeta    4\033[0m\033]0;Table 2\007'
        IFS= read -r line
        printf '\033[?25h\033[?1049l\033]0;Prompt\007'
        IFS= read -r line
        printf 'received %s' "$line"
        IFS= read -r line
        """#
    }
}

extension TerminalWindowTests {
    @Test
    func accessibilityTracksEditsBesideAWideCharacterAfterWrapping() async throws {
        let app = AppFixture(shellFixture(wrappedInputScript))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        try await waitFor("the shell to accept input") { terminal.window?.title == "Editing" }
        let columns = terminal.terminalDimensions.cols
        let prefix = String(repeating: "a", count: columns) + "界"
        terminal.insertText(prefix, replacementRange: NSRange(location: NSNotFound, length: 0))
        try app.type("x", keyCode: UInt16(kVK_ANSI_X), in: terminal)
        try await expectEditedCharacter("x", after: prefix, in: terminal)

        try app.type("\u{7f}", keyCode: UInt16(kVK_Delete), in: terminal)
        try await expectErasedCharacter(after: prefix, in: terminal)
        try app.type("y", keyCode: UInt16(kVK_ANSI_Y), in: terminal)
        try await expectEditedCharacter("y", after: prefix, in: terminal)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: terminal)
        try await waitFor("the shell to receive the edited line") {
            (terminal.accessibilityValue() as? String)?.hasSuffix("received " + prefix + "y")
                == true
        }
    }

    private func expectErasedCharacter(after prefix: String, in terminal: LocalProcessTerminalView)
        async throws
    {
        try await waitFor("Delete to erase x and move the caret beside 界") {
            guard let screen = terminal.terminalContentSnapshot(region: .viewport),
                let row = screen.rows.dropFirst().first
            else { return false }
            return screen.cursorColumn == 2 && (row.text == "界" || row.text == "界 ")
        }
        // A canonical PTY can echo backspace, space, backspace to erase the character.
        let text = try #require(terminal.accessibilityValue() as? String)
        #expect(text == prefix || text == prefix + " ")
        let caret = NSRange(location: prefix.utf16.count, length: 0)
        #expect(terminal.accessibilitySelectedTextRange() == caret)
        let wide = terminal.accessibilityFrame(
            for: NSRange(location: caret.location - 1, length: 1))
        let frame = terminal.accessibilityFrame(for: caret)
        #expect(abs(frame.minX - wide.maxX) < 0.01 && abs(frame.midY - wide.midY) < 0.01)
    }

    private func expectEditedCharacter(
        _ character: String, after prefix: String, in terminal: LocalProcessTerminalView
    ) async throws {
        try await waitFor("the PTY to echo \(character)") {
            terminal.visibleRowsText(1..<2) == ["界" + character]
        }
        let text = prefix + character
        #expect(terminal.accessibilityValue() as? String == text)
        #expect(terminal.accessibilityInsertionPointLineNumber() == 0)
        let caret = NSRange(location: text.utf16.count, length: 0)
        #expect(terminal.accessibilitySelectedTextRange() == caret)
        let edited = terminal.accessibilityRange(for: prefix.utf16.count)
        #expect(terminal.accessibilityString(for: edited) == character)
        let frame = terminal.accessibilityFrame(for: edited)
        try #require(!frame.isEmpty && terminal.accessibilityFrame().contains(frame))
        let wide = terminal.accessibilityFrame(
            for: NSRange(location: prefix.utf16.count - 1, length: 1))
        #expect(abs(wide.width - 2 * frame.width) < 0.01)
        #expect(abs(wide.maxX - frame.minX) < 0.01)
        let first = terminal.accessibilityFrame(for: NSRange(location: 0, length: 1))
        let end = terminal.accessibilityFrame(for: caret)
        #expect(abs(first.minY - frame.maxY) < 0.01)
        #expect(abs(wide.midY - frame.midY) < 0.01)
        #expect(abs(end.minX - frame.maxX) < 0.01 && abs(end.midY - frame.midY) < 0.01)
    }

    private var wrappedInputScript: String {
        #"""
        /bin/stty echo echoe erase '^?' || exit 1
        printf '\033]0;Editing\007'
        IFS= read -r line
        printf 'received %s' "$line"
        IFS= read -r line
        """#
    }
}
