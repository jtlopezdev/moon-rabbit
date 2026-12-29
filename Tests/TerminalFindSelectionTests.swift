import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func useSelectionForFindTakesTextFromTheFocusedPane() async throws {
        let app = try HostedCommandWindow(findSelectionShell)
        defer { app.close() }
        let controller = app.controller
        let window = app.window
        let original = controller.terminal
        try app.split(.right)
        let split = controller.terminal
        let board = original.findPasteboard
        try #require(board.name != .find && board.name != .general)
        try #require(split.findPasteboard.name == board.name)
        try await selectFindRange(0..<5, in: original)
        try await selectFindRange(6..<10, in: split)
        let item = try app.item("Use Selection for Find", in: "Find")
        #expect(item.keyEquivalent == "e" && item.keyEquivalentModifierMask == .command)
        try app.prepared.menuItem(item, in: app.root, target: app.delegate).activate {
            board.string(forType: .string) == "beta"
        }

        let editor = try #require(window.firstResponder as? NSTextView)
        #expect(editor.string == "beta")
        #expect(board.string(forType: .string) == "beta")
        #expect(original.getSelection() == "alpha")
        #expect(!original.subviews.contains { $0 is any TerminalFindBar })
    }

    @Test
    func useSelectionForFindRequiresATerminalSelectionAndNoSheet() async throws {
        let app = AppFixture(findSelectionShell)
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(terminal.window)
        let board = terminal.findPasteboard
        try #require(board.name != .find && board.name != .general)
        try #require(board.setString("prior search", forType: .string))
        let item = try useSelectionForFindItem(in: app)
        item.menu?.update()
        #expect(!item.isEnabled)
        try sendUseSelectionForFind(item, in: app)
        #expect(board.string(forType: .string) == "prior search")

        try await selectFindRange(0..<5, in: terminal)
        let alert = NSAlert()
        alert.beginSheetModal(for: window, completionHandler: nil)
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        item.menu?.update()
        #expect(!item.isEnabled)
        try sendUseSelectionForFind(item, in: app)
        #expect(board.string(forType: .string) == "prior search")
        #expect(!terminal.subviews.contains { $0 is any TerminalFindBar })
    }

    @Test
    func useSelectionForFindRejectsAnEmptyBlockAfterValidation() async throws {
        let app = AppFixture(findSelectionShell)
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let board = terminal.findPasteboard
        try #require(board.name != .find && board.name != .general)
        try #require(board.setString("prior search", forType: .string))
        try await selectFindRange(0..<5, in: terminal)
        let item = try useSelectionForFindItem(in: app)
        item.menu?.update()
        try #require(item.isEnabled)
        try selectBlankBlock(in: terminal)
        try #require(terminal.window?.firstResponder === terminal)
        let previous = board.changeCount
        try sendUseSelectionForFind(item, in: app)
        #expect(!terminal.subviews.contains { $0 is any TerminalFindBar })
        #expect(board.changeCount == previous)
        #expect(board.string(forType: .string) == "prior search")
        try #require(terminal.window?.firstResponder === terminal)
        item.menu?.update()
        #expect(!item.isEnabled)
    }

    private func selectBlankBlock(in terminal: LocalProcessTerminalView) throws {
        let cell = try #require(terminal.cellDimension)
        let y = terminal.bounds.maxY - cell.height / 2
        // Option-drag the space between alpha and beta. Block copy trims trailing spaces.
        try terminal.dragSelection(
            from: NSPoint(x: 5.5 * cell.width, y: y), to: NSPoint(x: 6.5 * cell.width, y: y),
            modifiers: .option)
        try #require(terminal.selectionActive && terminal.getSelection() == "")
    }

    private var findSelectionShell: ShellLaunchPlan {
        shellFixture("printf 'alpha beta\n'; IFS= read -r line")
    }

    private func selectFindRange(
        _ columns: Range<Int>, in terminal: LocalProcessTerminalView
    ) async throws {
        try await waitFor("the shell to print the selectable text") {
            String(decoding: terminal.getBufferAsData(), as: UTF8.self).contains("alpha beta")
        }
        terminal.setSelectionRange(
            start: Position(col: columns.lowerBound, row: 0),
            end: Position(col: columns.upperBound, row: 0))
    }

    private func useSelectionForFindItem(in app: AppFixture) throws -> NSMenuItem {
        let edit = try #require(app.application.mainMenu?.item(withTitle: "Edit")?.submenu)
        let find = try #require(edit.item(withTitle: "Find")?.submenu)
        let item = try #require(find.item(withTitle: "Use Selection for Find"))
        #expect(item.target === app.delegate)
        #expect(item.keyEquivalent == "e" && item.keyEquivalentModifierMask == .command)
        return item
    }

    private func sendUseSelectionForFind(_ item: NSMenuItem, in app: AppFixture) throws {
        let action = try #require(item.action)
        try #require(app.application.sendAction(action, to: item.target, from: item))
    }
}
