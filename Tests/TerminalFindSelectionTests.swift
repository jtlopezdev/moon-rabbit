import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func useSelectionForFindTakesTextFromTheFocusedPane() async throws {
        let app = AppFixture(findSelectionShell)
        let board = NSPasteboard.withUniqueName()
        defer {
            app.close()
            board.releaseGlobally()
        }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let original = controller.terminal
        let split = try app.splitRight(in: controller)
        try await selectFindRange(0..<5, in: original, board: board)
        try await selectFindRange(6..<10, in: split, board: board)
        let item = try useSelectionForFindItem(in: app)
        let active = try #require(split as? SystemAppearanceTerminalView)
        #expect(active.validateUserInterfaceItem(item))
        try sendUseSelectionForFind(item, to: active, in: app)

        let editor = try #require(window.firstResponder as? NSTextView)
        #expect(editor.string == "beta")
        #expect(board.string(forType: .string) == "beta")
        #expect(original.getSelection() == "alpha")
        #expect(!original.subviews.contains { $0 is any TerminalFindBar })
    }

    @Test
    func useSelectionForFindRequiresATerminalSelectionAndNoSheet() async throws {
        let app = AppFixture(findSelectionShell)
        let board = NSPasteboard.withUniqueName()
        defer {
            app.close()
            board.releaseGlobally()
        }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = try #require(controller.terminal as? SystemAppearanceTerminalView)
        terminal.findPasteboard = board
        try #require(board.setString("prior search", forType: .string))
        let item = try useSelectionForFindItem(in: app)
        #expect(!terminal.validateUserInterfaceItem(item))
        try sendUseSelectionForFind(item, to: terminal, in: app)
        #expect(board.string(forType: .string) == "prior search")

        try await selectFindRange(0..<5, in: terminal, board: board)
        let alert = NSAlert()
        alert.beginSheetModal(for: window, completionHandler: nil)
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        #expect(!terminal.validateUserInterfaceItem(item))
        try sendUseSelectionForFind(item, to: terminal, in: app)
        #expect(board.string(forType: .string) == "prior search")
        #expect(!terminal.subviews.contains { $0 is any TerminalFindBar })
    }

    private var findSelectionShell: ShellLaunchPlan {
        shellFixture("printf 'alpha beta\n'; IFS= read -r line")
    }

    private func selectFindRange(
        _ columns: Range<Int>, in terminal: LocalProcessTerminalView, board: NSPasteboard
    ) async throws {
        terminal.findPasteboard = board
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
        #expect(item.target == nil)
        #expect(item.keyEquivalent == "e" && item.keyEquivalentModifierMask == .command)
        return item
    }

    private func sendUseSelectionForFind(
        _ item: NSMenuItem, to terminal: SystemAppearanceTerminalView, in app: AppFixture
    ) throws {
        let action = try #require(item.action)
        try #require(app.application.sendAction(action, to: terminal, from: item))
    }
}
