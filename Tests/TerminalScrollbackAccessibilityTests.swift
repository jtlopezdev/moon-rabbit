// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

private let readingTarget = "scrollback target 271828"

extension TerminalWindowTests {
    @Test
    func findKeepsReadableHistoryThroughNewOutputAndCopiesItBackToTheShell() async throws {
        let board = NSPasteboard.withUniqueName()
        let find = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            find.releaseGlobally()
        }
        let app = AppFixture(shellFixture(scrollingOutput)) {
            SwiftTermSession(frame: $0, clipboardPasteboard: board)
        }
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        terminal.findPasteboard = find
        try await waitFor("history to scroll out of view") { terminal.window?.title == "Live" }
        let live = try #require(terminal.accessibilityValue() as? String)
        try #require(live.contains("live>") && !live.contains(readingTarget))
        let beforeFind = board.changeCount
        try findHistory(readingTarget, in: terminal, app: app)
        try await expectStableReadingPosition(readingTarget, in: terminal)
        #expect(board.changeCount == beforeFind)
        try await returnSelection(readingTarget, in: terminal, app: app, board: board)
    }

    private var scrollingOutput: String {
        #"""
        /bin/stty -echo || exit 1
        printf '\#(readingTarget)\n'
        /usr/bin/jot -w 'fixture line %d' 200
        printf 'live> \033]0;Live\007'
        IFS= read -r signal && [ "$signal" = advance ] || exit 2
        /usr/bin/jot -w 'update %d' 50
        printf 'next> \033]0;Updated\007'
        IFS= read -r line
        printf 'fixture received %s' "$line"
        IFS= read -r line
        """#
    }

    private func findHistory(
        _ target: String, in terminal: LocalProcessTerminalView, app: AppFixture
    ) throws {
        let window = try #require(terminal.window)
        try app.press("f", keyCode: UInt16(kVK_ANSI_F), in: window)
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.insertText(
            target, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        window.contentView?.layoutSubtreeIfNeeded()
        let bar = try activeFindBar(in: terminal)
        let field = try #require(findSearchField(in: bar))
        #expect(field.currentEditor() === editor)
        #expect(
            !field.visibleRect.isEmpty
                && terminal.bounds.contains(field.convert(field.bounds, to: terminal)))
        #expect(terminal.accessibilitySelectedText() == target)
        #expect(terminal.getSelection() == target)
        try app.type("\u{1B}", keyCode: UInt16(kVK_Escape), in: editor)
        #expect(bar.isHidden)
        #expect(window.firstResponder === terminal)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
        let line = terminal.accessibilityRange(forLine: 0)
        #expect(terminal.accessibilityString(for: line) == target + "\n")
        let range = terminal.accessibilitySelectedTextRange()
        #expect(range == NSRange(location: 0, length: target.utf16.count))
        #expect(terminal.accessibilityString(for: range) == target)
        let frame = terminal.accessibilityFrame(for: range)
        #expect(!frame.isEmpty && terminal.accessibilityFrame().contains(frame))
    }

    private func expectStableReadingPosition(
        _ target: String, in terminal: LocalProcessTerminalView
    ) async throws {
        let before = try #require(terminal.accessibilityValue() as? String)
        try #require(before.hasPrefix(target + "\n"))
        #expect(terminal.accessibilityInsertionPointLineNumber() == NSNotFound)
        // Release the producer without a UI key event, which would scroll back to live input.
        terminal.process.send(data: Array("advance\n".utf8)[...])
        try await waitFor("new output behind the selected history") {
            terminal.window?.title == "Updated"
        }
        let live = try #require(
            terminal.terminalContentSnapshot(region: .history(maximumScrollbackRows: 0)))
        #expect(live.rows.contains { $0.text == "update 50" })
        #expect(terminal.visibleRowsText(0..<1) == [target])
        #expect(terminal.accessibilityValue() as? String == before)
        #expect(terminal.accessibilitySelectedText() == target)
        #expect(terminal.accessibilityInsertionPointLineNumber() == NSNotFound)
    }

    private func returnSelection(
        _ target: String, in terminal: LocalProcessTerminalView, app: AppFixture,
        board: NSPasteboard
    ) async throws {
        let window = try #require(terminal.window)
        try copyThroughMenu(in: window, app: app)
        try #require(board.string(forType: .string) == target)
        try pasteThroughMenu(in: window, app: app)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: terminal)
        try await waitFor("pasted history to reach live input") {
            (terminal.accessibilityValue() as? String)?.hasSuffix("fixture received " + target)
                == true
        }
        #expect(terminal.accessibilityInsertionPointLineNumber() != NSNotFound)
    }
}

extension TerminalWindowTests {
    @Test(arguments: [NSScroller.Style.legacy, .overlay])
    func doubledTextReflowsAndFindReturnsToTheNarrowSplitForEditing(scroller: NSScroller.Style)
        async throws
    {
        let find = NSPasteboard.withUniqueName()
        defer { find.releaseGlobally() }
        let app = AppFixture(shellFixture(zoomedPrompt))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let left = controller.terminal
        let right = try app.splitRight(in: controller)
        right.scrollerStyle = scroller
        right.findPasteboard = find
        try await waitFor("both split prompts") {
            [left, right].allSatisfy {
                ($0.accessibilityValue() as? String) == readingTarget + "\n> "
            }
        }
        let size = left.font.pointSize
        try doubleTextSize(in: window, app: app, terminal: right)
        #expect(left.font.pointSize == size)
        try resizeForReading(window, pane: right, target: readingTarget)
        #expect(right.font.pointSize == size * 2)
        try findHistory(readingTarget, in: right, app: app)
        try await editAtPrompt(in: right, app: app)
        #expect(left.accessibilityValue() as? String == readingTarget + "\n> ")
    }

    private var zoomedPrompt: String {
        #"""
        /bin/stty echo echoe erase '^?' || exit 1
        printf '\#(readingTarget)\n> '
        IFS= read -r line
        printf 'reply:%s' "$line"
        IFS= read -r line
        """#
    }

    private func resizeForReading(
        _ window: NSWindow, pane: LocalProcessTerminalView, target: String
    ) throws {
        let enlarged = pane.terminalDimensions
        let size = NSSize(width: 320, height: 256)
        window.setContentSize(size)
        let content = try #require(window.contentView)
        content.layoutSubtreeIfNeeded()
        #expect(content.bounds.size == size)
        let screen = try #require(pane.terminalContentSnapshot(region: .viewport))
        #expect(screen.dimensions.cols < enlarged.cols && screen.dimensions.rows < enlarged.rows)
        try #require(screen.rows.dropFirst().first?.isWrapped == true)
        let line = pane.accessibilityRange(forLine: 0)
        #expect(pane.accessibilityString(for: line) == target + "\n")
        #expect(pane.accessibilityValue() as? String == target + "\n> ")
        #expect(pane.accessibilityInsertionPointLineNumber() == 1)
    }

    private func editAtPrompt(in terminal: LocalProcessTerminalView, app: AppFixture) async throws {
        try app.type("x", keyCode: UInt16(kVK_ANSI_X), in: terminal)
        try await waitFor("the enlarged prompt to echo x") {
            (terminal.accessibilityValue() as? String)?.hasSuffix("> x") == true
        }
        try app.type("\u{7f}", keyCode: UInt16(kVK_Delete), in: terminal)
        try await waitFor("Delete to return the cursor to the prompt") {
            guard let screen = terminal.terminalContentSnapshot(region: .viewport),
                let row = screen.rows.first(where: { $0.absoluteRow == screen.cursorRow })
            else { return false }
            return screen.cursorColumn == 2 && (row.text == "> " || row.text == ">  ")
        }
        let erased = try #require(terminal.accessibilityValue() as? String)
        #expect(erased.hasSuffix("> ") || erased.hasSuffix(">  "))
        try app.type("y", keyCode: UInt16(kVK_ANSI_Y), in: terminal)
        try await waitFor("the enlarged prompt to show the edit") {
            (terminal.accessibilityValue() as? String)?.hasSuffix("> y") == true
        }
        try app.type("\r", keyCode: UInt16(kVK_Return), in: terminal)
        try await waitFor("the focused shell to receive the edit") {
            (terminal.accessibilityValue() as? String)?.hasSuffix("reply:y") == true
        }
    }
}
