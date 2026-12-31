// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

private let readingTarget = "scrollback target 271828"

extension TerminalWindowTests {
    @Test
    func findKeepsReadableHistoryThroughNewOutputAndCopiesItBackToTheShell() async throws {
        let (app, terminal, board) = try openCopyTerminal(scrollingOutput)
        try await waitFor("history to scroll out of view") {
            terminal.window?.title == "Live"
                && terminal.displayedRevision == terminal.session.liveRevision
        }
        let live = try #require(terminal.accessibleOutput)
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
        _ target: String, in terminal: PrismTerminalView, app: AppFixture
    ) throws {
        let window = try #require(terminal.window)
        let field = try enterFindQuery(target, in: terminal, app: app)
        window.contentView?.layoutSubtreeIfNeeded()
        let bar = try activeFindBar(in: terminal)
        let editor = try #require(window.firstResponder as? NSTextView)
        #expect(field.currentEditor() === editor)
        #expect(
            !field.visibleRect.isEmpty
                && terminal.bounds.contains(field.convert(field.bounds, to: terminal)))
        #expect(terminal.accessibilitySelectedText() == target)
        #expect(terminal.selectedPlainText == target)
        try app.type(.escape, in: editor)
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
        _ target: String, in terminal: PrismTerminalView
    ) async throws {
        let before = try #require(terminal.accessibleOutput)
        try #require(before.hasPrefix(target + "\n"))
        #expect(terminal.accessibilityInsertionPointLineNumber() == 0)
        #expect(terminal.session.machine.cursor == nil)
        // Release the producer without a UI key event, which would scroll back to live input.
        try #require(terminal.session.writer.enqueue(Array("advance\n".utf8)) == true)
        try await eventually(terminal.window?.title, equals: "Updated")
        try await eventually(terminal.displayedRevision == terminal.session.liveRevision)
        let machine = terminal.session.machine
        #expect(machine.textRows().suffix(machine.rows).contains { $0.text == "update 50" })
        #expect(terminal.visibleRowsText(0..<1) == [target])
        #expect(terminal.accessibleOutput == before)
        #expect(terminal.accessibilitySelectedText() == target)
        #expect(terminal.accessibilityInsertionPointLineNumber() == 0)
        #expect(terminal.session.machine.cursor == nil)
    }

    private func returnSelection(
        _ target: String, in terminal: PrismTerminalView, app: AppFixture,
        board: NSPasteboard
    ) async throws {
        let window = try #require(terminal.window)
        try app.copyThroughMenu(in: window)
        try #require(board.string(forType: .string) == target)
        try app.pasteThroughMenu(in: window)
        try app.type(.enter, in: terminal)
        try await waitFor("pasted history to reach live input") {
            (terminal.accessibleOutput)?.hasSuffix("fixture received " + target)
                == true
        }
        #expect(terminal.accessibilityInsertionPointLineNumber() == 0)
        #expect(terminal.session.machine.cursor != nil)
    }
}

extension TerminalWindowTests {
    @Test(arguments: [NSScroller.Style.legacy, .overlay])
    func doubledTextReflowsAndFindReturnsToTheNarrowSplitForEditing(scroller: NSScroller.Style)
        async throws
    {
        let (app, _, window, left, right) = try AppFixture(shellFixture(zoomedPrompt))
            .openSplit()
        if scroller == .legacy { notifyScrollerPreferenceChanged() }
        try await waitFor("both split prompts") {
            [left, right].allSatisfy {
                $0.accessibleOutput == readingTarget + "\n> "
            }
        }
        let size = try #require(left.font?.pointSize)
        try doubleTextSize(in: window, app: app, terminal: right)
        #expect(left.font?.pointSize == size)
        try resizeForReading(window, pane: right, target: readingTarget)
        #expect(right.font?.pointSize == size * 2)
        try findHistory(readingTarget, in: right, app: app)
        try await editAtPrompt(in: right, app: app)
        #expect(left.accessibleOutput == readingTarget + "\n> ")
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
        _ window: NSWindow, pane: PrismTerminalView, target: String
    ) throws {
        let enlarged = pane.terminalDimensions
        let size = NSSize(width: 320, height: 256)
        window.setContentSize(size)
        let content = try #require(window.contentView)
        content.layoutSubtreeIfNeeded()
        #expect(content.bounds.size == size)
        let screen = pane.session.machine
        #expect(screen.columns < enlarged.cols && screen.rows < enlarged.rows)
        try #require(screen.viewportJoins.dropFirst().first == true)
        let line = pane.accessibilityRange(forLine: 0)
        #expect(pane.accessibilityString(for: line) == target + "\n")
        #expect(pane.accessibleOutput == target + "\n> ")
        #expect(pane.accessibilityInsertionPointLineNumber() == 0)
        let row = try #require(screen.cursor?.row)
        #expect(screen.viewportJoins.prefix(row + 1).dropFirst().filter { !$0 }.count == 1)
    }

    private func editAtPrompt(in terminal: PrismTerminalView, app: AppFixture) async throws {
        try app.type(.x, in: terminal)
        try await eventually((terminal.accessibleOutput)?.hasSuffix("> x") == true)
        try app.type("\u{7f}", keyCode: UInt16(kVK_Delete), in: terminal)
        try await waitFor("Delete to return the cursor to the prompt") {
            guard let cursor = terminal.session.machine.cursor else { return false }
            let row = terminal.visibleLines[cursor.row]
            return cursor.column == 2 && (row == "> " || row == ">  ")
        }
        let erased = try #require(terminal.accessibleOutput)
        #expect(erased.hasSuffix("> ") || erased.hasSuffix(">  "))
        try app.type(.y, in: terminal)
        try await eventually((terminal.accessibleOutput)?.hasSuffix("> y") == true)
        try app.type(.enter, in: terminal)
        try await waitFor("the focused shell to receive the edit") {
            (terminal.accessibleOutput)?.hasSuffix("reply:y") == true
        }
    }
}
