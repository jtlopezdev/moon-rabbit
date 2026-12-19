import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func findFitsTheActivePaneAtMinimumWindowWidth(split: Bool) throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = split ? try app.splitRight(in: controller) : controller.terminal
        terminal.scrollerStyle = .overlay
        window.setContentSize(NSSize(width: window.minSize.width, height: window.frame.height))
        try app.press("f", keyCode: UInt16(kVK_ANSI_F), in: window)
        window.contentView?.layoutSubtreeIfNeeded()

        let bar = try activeFindBar(in: terminal)
        let field = try #require(findSearchField(in: bar))
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.selectAll(nil)
        try app.type("q", keyCode: UInt16(kVK_ANSI_Q), in: editor)
        #expect(terminal.bounds.width <= (split ? 120 : 260))
        terminal.applyScrollerState(.init(isEnabled: true, doubleValue: 0.5, knobProportion: 0.2))
        terminal.showOverlayScroller()
        try expectOverlayTarget(in: terminal)
        try expectFindFits(bar: bar, field: field, in: terminal)
    }

    func expectFindFits(bar: any TerminalFindBar, field: NSSearchField, in terminal: NSView)
        throws
    {
        let cell = try #require(field.cell as? NSSearchFieldCell)
        try expectSearchTargets(in: field)
        #expect(cell.accessibilityLabel() == "Find in Terminal")
        #expect(cell.searchButtonCell?.accessibilityLabel() == "Find Options")
        let barFrame = bar.convert(bar.bounds, to: terminal)
        let fieldFrame = field.convert(field.bounds, to: terminal)
        #expect(
            terminal.bounds.contains(barFrame),
            "Pane \(NSStringFromRect(terminal.bounds)), Find bar \(NSStringFromRect(barFrame))")
        #expect(
            terminal.bounds.contains(fieldFrame), "Search field \(NSStringFromRect(fieldFrame))")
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
        let app = AppFixture(shellFixture("printf 'q find-ready\\n'; IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try app.splitPane(split, in: controller)
        let terminal = controller.terminal
        let recorder = observeFindFeedback(in: terminal, keyWindow: keyWindow)
        try await waitFor("Find output") { terminal.visibleRowsText(0..<1) == ["q find-ready"] }
        window.setFrame(NSRect(origin: window.frame.origin, size: window.minSize), display: true)
        #expect(window.frame.size == window.minSize)
        try app.press("f", keyCode: UInt16(kVK_ANSI_F), in: window)
        let bar = try activeFindBar(in: terminal)
        let field = try #require(findSearchField(in: bar))
        let editor = try #require(window.firstResponder as? NSTextView)
        try chooseFindItem("Regular Expression", in: field)
        #expect(!bar.showsMatchCount)
        try verifyFindFeedback(in: bar, editor: editor, app: app) { messages, step in
            recorder.expectMessages(keyWindow ? messages : [], in: window, step)
        }
        #expect(terminal.getSelection() == "q")
        recorder.expectMessages(keyWindow ? [invalidPatternMessage, "No matches"] : [], in: window)
    }

    private func verifyFindFeedback(
        in bar: any TerminalFindBar, editor: NSTextView, app: AppFixture,
        checkAnnouncements: ([String], Comment) -> Void
    ) throws {
        let edits = [
            ("[", kVK_ANSI_LeftBracket, [invalidPatternMessage]),
            ("z", kVK_ANSI_Z, ["No matches"]),
            ("q", kVK_ANSI_Q, []),
        ]
        var messages: [String] = []
        checkAnnouncements(messages, "Before typing")
        for (key, code, expected) in edits {
            editor.selectAll(nil)
            try app.type(key, keyCode: UInt16(code), in: editor)
            messages += expected
            checkAnnouncements(messages, "After typing \(key)")
            if !expected.isEmpty {
                try app.type("\r", keyCode: UInt16(kVK_Return), in: editor)
                checkAnnouncements(messages, "After pressing Return for \(key)")
            }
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

    var findNavigationPlan: ShellLaunchPlan {
        shellFixture("printf 'q first\\nq second\\nq third\\nfind-ready\\n'; IFS= read -r line")
    }

    func findNavigationTerminal(in app: AppFixture) async throws -> LocalProcessTerminalView {
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        try await waitFor("the Find fixture to print all matches") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains("find-ready")
        }
        return terminal
    }

    @Test
    func findMenuAndReturnNavigateAndEscapeRestoresPaneFocus() async throws {
        let app = AppFixture(findNavigationPlan)
        defer { app.close() }
        let terminal = try await findNavigationTerminal(in: app)
        let window = try #require(terminal.window)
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

    func verifyFindNavigation(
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

}
