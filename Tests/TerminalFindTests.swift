import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func findFitsTheActivePaneAtMinimumWindowWidth(split: Bool) throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = split ? try app.splitRight(in: controller) : controller.terminal
        window.setContentSize(NSSize(width: window.minSize.width, height: window.frame.height))
        try app.press("f", keyCode: UInt16(kVK_ANSI_F), in: window)
        window.contentView?.layoutSubtreeIfNeeded()

        let bar = try activeFindBar(in: terminal)
        let field = try #require(findSearchField(in: bar))
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.selectAll(nil)
        try app.type("q", keyCode: UInt16(kVK_ANSI_Q), in: editor)
        #expect(terminal.bounds.width <= (split ? 120 : 260))
        try expectFindFits(bar: bar, field: field, in: terminal)
    }

    private func expectFindFits(bar: any TerminalFindBar, field: NSSearchField, in terminal: NSView)
        throws
    {
        let cell = try #require(field.cell as? NSSearchFieldCell)
        #expect(cell.accessibilityLabel() == "Find in Terminal")
        #expect(cell.searchButtonCell?.accessibilityLabel() == "Find Options")
        let barFrame = bar.convert(bar.bounds, to: terminal)
        let fieldFrame = field.convert(field.bounds, to: terminal)
        let textFrame = field.convert(cell.searchTextRect(forBounds: field.bounds), to: terminal)
        #expect(
            terminal.bounds.contains(barFrame),
            "Pane \(NSStringFromRect(terminal.bounds)), Find bar \(NSStringFromRect(barFrame))")
        #expect(
            terminal.bounds.contains(fieldFrame), "Search field \(NSStringFromRect(fieldFrame))")
        #expect(
            textFrame.intersection(terminal.bounds).width >= 24,
            "Editable search text \(NSStringFromRect(textFrame))")
    }

    @Test
    func findMenuTogglesSearchOptions() throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try app.press("f", keyCode: UInt16(kVK_ANSI_F), in: window)
        let bar = try activeFindBar(in: controller.terminal)
        let field = try #require(findSearchField(in: bar))
        #expect(bar.options == SearchOptions())

        let options = [
            ("Match Case", SearchOptions(caseSensitive: true)),
            ("Regular Expression", SearchOptions(regex: true)),
            ("Whole Words", SearchOptions(wholeWord: true)),
        ]
        for (title, expected) in options {
            try expectFindOption(title, in: field, bar: bar, expected: expected)
        }
        try chooseFindItem("Done", in: field)
        #expect(bar.isHidden)
        #expect(window.firstResponder === controller.terminal)
    }

    private func expectFindOption(
        _ title: String, in field: NSSearchField, bar: any TerminalFindBar, expected: SearchOptions
    ) throws {
        try chooseFindItem(title, in: field)
        #expect(bar.options == expected)
        #expect(field.searchMenuTemplate?.item(withTitle: title)?.state == .on)
        try chooseFindItem(title, in: field)
        #expect(bar.options == SearchOptions())
        #expect(field.searchMenuTemplate?.item(withTitle: title)?.state == .off)
    }

    @Test(arguments: [nil, SplitDirection.right, .below], [false, true])
    func compactFindShowsFailuresAndClearsThemOnEdit(split: SplitDirection?, keyWindow: Bool)
        async throws
    {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let app = AppFixture(shellFixture("printf 'q find-ready\\n'; IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try splitForFind(split, in: controller, app: app)
        let terminal = controller.terminal
        var announcements: [String] = []
        observeFindFeedback(in: terminal, board: board, keyWindow: keyWindow) {
            announcements.append($0)
        }
        try await waitFor("Find output") { terminal.visibleRowsText(0..<1) == ["q find-ready"] }
        window.setFrame(NSRect(origin: window.frame.origin, size: window.minSize), display: true)
        #expect(window.frame.size == window.minSize)
        try app.press("f", keyCode: UInt16(kVK_ANSI_F), in: window)
        let bar = try activeFindBar(in: terminal)
        let field = try #require(findSearchField(in: bar))
        let editor = try #require(window.firstResponder as? NSTextView)
        try chooseFindItem("Regular Expression", in: field)
        #expect(!bar.showsMatchCount)
        try verifyFindFeedback(in: bar, editor: editor, app: app)
        #expect(terminal.getSelection() == "q")
        #expect(announcements == (keyWindow ? [invalidPatternMessage, "No matches"] : []))
    }

    private func verifyFindFeedback(
        in bar: any TerminalFindBar, editor: NSTextView, app: AppFixture
    ) throws {
        let edits = [
            ("[", kVK_ANSI_LeftBracket, [invalidPatternMessage]),
            ("z", kVK_ANSI_Z, ["No matches"]),
            ("q", kVK_ANSI_Q, []),
        ]
        for (key, code, expected) in edits {
            editor.selectAll(nil)
            try app.type(key, keyCode: UInt16(code), in: editor)
            if !expected.isEmpty { try app.type("\r", keyCode: UInt16(kVK_Return), in: editor) }
            #expect(bar.window?.firstResponder === editor)
            bar.window?.contentView?.layoutSubtreeIfNeeded()
            let field = try #require(findSearchField(in: bar))
            let pane = try #require(bar.superview)
            try expectFindFits(bar: bar, field: field, in: pane)
            let labels = visibleFindFeedback(in: bar)
            #expect(labels.compactMap { $0.cell?.accessibilityValue() as? String } == expected)
            for label in labels { try expectFindFeedbackFits(label, in: bar) }
        }
    }

    func expectFindFeedbackFits(_ label: NSTextField, in bar: NSView) throws {
        let cell = try #require(label.cell)
        let pane = try #require(bar.superview)
        #expect(pane.bounds.contains(label.convert(label.bounds, to: pane)))
        let size = NSSize(width: label.bounds.width, height: .greatestFiniteMagnitude)
        #expect(bar.bounds.contains(label.convert(label.bounds, to: bar)))
        #expect(label.visibleRect.contains(label.bounds))
        #expect(
            label.bounds.height
                >= cell.cellSize(forBounds: NSRect(origin: .zero, size: size)).height)
    }

    func visibleFindFeedback(in view: NSView) -> [NSTextField] {
        guard !view.isHidden else { return [] }
        if let label = view as? NSTextField, label.cell?.accessibilityRole() == .staticText {
            return [label]
        }
        return view.subviews.flatMap(visibleFindFeedback)
    }

    @Test
    func findMenuAndReturnNavigateAndEscapeRestoresPaneFocus() async throws {
        let app = AppFixture(
            shellFixture("printf 'q first\\nq second\\nq third\\nfind-ready\\n'; IFS= read -r line")
        )
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        try await waitFor("the Find fixture to print all matches") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains("find-ready")
        }
        try app.press("f", keyCode: UInt16(kVK_ANSI_F), in: window)
        let bar = try activeFindBar(in: terminal)
        let field = try #require(findSearchField(in: bar))
        let editor = try #require(window.firstResponder as? NSTextView)
        #expect(!terminal.isAccessibilityFocused())
        editor.selectAll(nil)
        try app.type("q", keyCode: UInt16(kVK_ANSI_Q), in: editor)
        try await verifyFindNavigation(field: field, editor: editor, terminal: terminal, app: app)
        try app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: editor)
        #expect(bar.isHidden)
        #expect(window.firstResponder === terminal)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
    }

    private func verifyFindNavigation(
        field: NSSearchField, editor: NSTextView, terminal: LocalProcessTerminalView,
        app: AppFixture
    ) async throws {
        let initial = terminal.searchMatchSummary("q")
        #expect(initial.total == 3 && (1...3).contains(initial.index))
        let nextMatch = initial.index % 3 + 1
        try chooseFindItem("Find Next", in: field)
        #expect(terminal.searchMatchSummary("q").index == nextMatch)
        try chooseFindItem("Find Previous", in: field)
        #expect(terminal.searchMatchSummary("q").index == initial.index)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: editor)
        #expect(terminal.searchMatchSummary("q").index == nextMatch)
        try postShiftReturn(in: editor, app: app)
        try await waitFor("Shift-Return to select the previous match") {
            terminal.searchMatchSummary("q").index == initial.index
        }
        let cell = try #require(field.cell as? NSSearchFieldCell)
        _ = cell.accessibilityPerformConfirm()
        #expect(terminal.searchMatchSummary("q").index == nextMatch)
    }

    private func postShiftReturn(in editor: NSTextView, app: AppFixture) throws {
        let window = try #require(editor.window)
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .shift, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "\r",
                charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: UInt16(kVK_Return)))
        app.application.postEvent(event, atStart: true)
    }

    func chooseFindItem(_ title: String, in field: NSSearchField) throws {
        let menu = try #require(field.searchMenuTemplate)
        let item = try #require(menu.item(withTitle: title))
        menu.performActionForItem(at: menu.index(of: item))
    }

    func activeFindBar(in terminal: NSView) throws -> any TerminalFindBar {
        try #require(terminal.subviews.compactMap { $0 as? any TerminalFindBar }.first)
    }

    func findSearchField(in view: NSView) -> NSSearchField? {
        (view as? NSSearchField) ?? view.subviews.lazy.compactMap(findSearchField).first
    }
}
