// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func accessibilityFollowsInPlaceRedrawsAndReturnsToThePrompt() async throws {
        let fixture = try HostedPrism(redrawScript).scoped()
        let terminal = fixture.terminal
        try await expectTable(in: terminal, counts: (1, 2), inverseRow: nil)
        try fixture.host.pressKey(.return)
        try await expectTable(in: terminal, counts: (3, 2), inverseRow: 1)
        try fixture.host.pressKey(.return)
        try await expectTable(in: terminal, counts: (3, 4), inverseRow: 2)
        try fixture.host.pressKey(.return)
        try await waitFor("the normal screen to return") {
            terminal.window?.title == "Prompt" && !terminal.session.alternate
        }
        #expect(!terminal.session.alternate)
        #expect(terminal.accessibleOutput == "ready> ")
        #expect(terminal.accessibilityInsertionPointLineNumber() == 0)
        #expect(terminal.accessibilitySelectedTextRange() == NSRange(location: 0, length: 0))
        #expect(terminal.session.machine.cursor?.column == 7)
        try fixture.host.typePrintableASCII("x")
        try fixture.host.pressKey(.return)
        try await eventually(terminal.accessibleOutput, equals: "ready> received x")
    }

    private func expectTable(
        in terminal: PrismTerminalView, counts: (Int, Int), inverseRow: Int?
    ) async throws {
        let stage = inverseRow ?? 0
        try await waitFor("redraw \(stage)") {
            terminal.window?.title == "Table \(stage)"
                && terminal.displayedRevision == terminal.session.liveRevision
        }
        let viewport = terminal.session.machine
        let rows = ["Name    Count", "alpha   \(counts.0)", "beta    \(counts.1)"]
        #expect(viewport.alternate)
        try #require(terminal.visibleRowsText(0..<rows.count) == rows)
        #expect(terminal.accessibleOutput == rows.joined(separator: "\n"))
        #expect(terminal.accessibilityInsertionPointLineNumber() == 0)
        #expect(viewport.cursor?.row == (inverseRow == nil ? 2 : nil))
        #expect(terminal.accessibilitySelectedText() == nil)
        let firstColumn = try countColumnFrame(in: terminal, line: 0)
        for (index, text) in rows.enumerated() {
            let cells = viewport.viewportContent[index].prefix(text.count)
            #expect(
                cells.allSatisfy { $0.style.inverse == (index == inverseRow) })
            let line = terminal.accessibilityRange(forLine: index)
            let expected = text + "\n"
            #expect(terminal.accessibilityString(for: line) == expected)
            let frame = try countColumnFrame(in: terminal, line: index)
            #expect(abs(frame.minX - firstColumn.minX) < 1)
            #expect(abs(frame.maxY - firstColumn.maxY + CGFloat(index) * frame.height) < 1)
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
        let fixture = try HostedPrism(wrappedInputScript).scoped()
        let terminal = fixture.terminal
        try await waitFor("the shell to accept input") { terminal.window?.title == "Editing" }
        let columns = terminal.terminalDimensions.cols
        let prefix = String(repeating: "a", count: columns) + "界"
        // Prism commits composed input through its input client. The displayed
        // transcript is a read-only NSTextView.
        let client = try #require(terminal.inputContext?.client)
        client.insertText(prefix, replacementRange: NSRange(location: NSNotFound, length: 0))
        try fixture.host.typePrintableASCII("x")
        let original = try await editedCell("x", after: prefix, in: terminal)

        try fixture.host.pressKey(.delete)
        try await expectErasedCharacter(after: prefix, at: original, in: terminal)
        try fixture.host.typePrintableASCII("y")
        let replacement = try await editedCell("y", after: prefix, in: terminal)
        #expect(replacement == original)
        try fixture.host.pressKey(.return)
        try await waitFor("the shell to receive the edited line") {
            (terminal.accessibleOutput)?.hasSuffix("received " + prefix + "y")
                == true
        }
    }

    private func expectErasedCharacter(
        after prefix: String, at original: NSRect, in terminal: PrismTerminalView
    )
        async throws
    {
        try await waitFor("Delete to erase x and move the caret beside 界") {
            let cursor = terminal.session.machine.cursor
            let row = terminal.visibleLines.dropFirst().first
            return cursor?.row == 1 && cursor?.column == 2 && (row == "界" || row == "界 ")
        }
        // A canonical PTY can echo backspace, space, backspace to erase the character.
        let text = try #require(terminal.accessibleOutput)
        #expect(text == prefix || text == prefix + " ")
        #expect(terminal.accessibilitySelectedTextRange() == NSRange(location: 0, length: 0))
        let window = try #require(terminal.window)
        let frame = window.convertToScreen(terminal.convert(terminal.cursorRect, to: nil))
        #expect(abs(frame.minX - original.minX) < 1 && abs(frame.midY - original.midY) < 1)
    }

    private func editedCell(
        _ character: String, after prefix: String, in terminal: PrismTerminalView
    ) async throws -> NSRect {
        try await eventually(terminal.visibleRowsText(1..<2), equals: ["界" + character])
        let text = prefix + character
        #expect(terminal.accessibleOutput == text)
        #expect(terminal.accessibilityInsertionPointLineNumber() == 0)
        #expect(terminal.accessibilitySelectedTextRange() == NSRange(location: 0, length: 0))
        #expect(terminal.session.machine.cursor?.column == 3)
        let edited = terminal.accessibilityRange(for: prefix.utf16.count)
        #expect(terminal.accessibilityString(for: edited) == character)
        let frame = terminal.accessibilityFrame(for: edited)
        try #require(!frame.isEmpty && terminal.accessibilityFrame().contains(frame))
        let wide = terminal.accessibilityFrame(
            for: NSRange(location: prefix.utf16.count - 1, length: 1))
        #expect(abs(wide.width - 2 * frame.width) < 1)
        #expect(abs(wide.maxX - frame.minX) < 1)
        let first = terminal.accessibilityFrame(for: NSRange(location: 0, length: 1))
        let window = try #require(terminal.window)
        let end = window.convertToScreen(terminal.convert(terminal.cursorRect, to: nil))
        #expect(abs(first.minY - frame.maxY) < 1)
        #expect(abs(wide.midY - frame.midY) < 1)
        #expect(abs(end.minX - frame.maxX) < 1 && abs(end.midY - frame.midY) < 1)
        return frame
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
