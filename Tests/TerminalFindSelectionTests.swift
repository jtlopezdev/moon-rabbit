@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func useSelectionForFindTakesTextFromTheFocusedPane() async throws {
        let (app, controller, window) = try HostedCommandWindow(findSelectionShell).openWindow()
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

    @Test(arguments: [false, true])
    func useSelectionForFindRejectsInvalidTargets(emptyBlock: Bool) async throws {
        let (app, terminal) = try AppFixture(findSelectionShell).openTerminal()
        let window = try #require(terminal.window)
        let board = terminal.findPasteboard
        try #require(board.name != .find && board.name != .general)
        try #require(board.setString("prior search", forType: .string))
        if emptyBlock { try await selectFindRange(0..<5, in: terminal) }
        let item = try useSelectionForFindItem(in: app)
        item.menu?.update()
        if emptyBlock {
            try #require(item.isEnabled)
            try selectBlankBlock(in: terminal)
            try #require(window.firstResponder === terminal)
        } else {
            #expect(!item.isEnabled)
            try expectRejectedFind(item, in: app)
            try await selectFindRange(0..<5, in: terminal)
            try blockInput(in: window)
            item.menu?.update()
            #expect(!item.isEnabled)
        }
        try expectRejectedFind(item, in: app)
        if emptyBlock { try #require(window.firstResponder === terminal) }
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

    private func selectFindRange(
        _ columns: Range<Int>, in terminal: LocalProcessTerminalView
    ) async throws {
        try await expectOutput("alpha beta", in: terminal.transcript)
        terminal.setSelectionRange(
            start: Position(col: columns.lowerBound, row: 0),
            end: Position(col: columns.upperBound, row: 0))
    }

    private func useSelectionForFindItem(in app: AppFixture) throws -> NSMenuItem {
        let item = try app.item("Use Selection for Find", in: "Find")
        #expect(item.target === app.delegate)
        #expect(item.keyEquivalent == "e" && item.keyEquivalentModifierMask == .command)
        return item
    }

    private func expectRejectedFind(_ item: NSMenuItem, in app: AppFixture) throws {
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let board = terminal.findPasteboard
        let previous = board.changeCount
        try app.dispatch(item)
        #expect(!terminal.subviews.contains { $0 is any TerminalFindBar })
        #expect(board.changeCount == previous)
        #expect(board.string(forType: .string) == "prior search")
    }
}

private let findSelectionShell = ShellLaunchPlan.prompt("'alpha beta\n'")
