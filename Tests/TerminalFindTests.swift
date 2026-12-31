import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func findFitsTheActivePaneAtMinimumWindowWidth(split: Bool) throws {
        let (app, controller, window) = try HostedCommandWindow(.waitingForInput).openWindow()
        if split { try app.split(.right) }
        let terminal = controller.terminal
        window.setContentSize(NSSize(width: window.minSize.width, height: window.frame.height))
        try app.openFind()
        window.contentView?.layoutSubtreeIfNeeded()

        let bar = try activeFindBar(in: terminal)
        let field = try #require(findSearchField(in: bar))
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.selectAll(nil)
        try #require(window.firstResponder === editor)
        try app.prepared.host.typePrintableASCII("q")
        #expect(terminal.bounds.width <= (split ? 120 : 260))
        #expect(terminal.enclosingScrollView == nil)
        window.contentView?.layoutSubtreeIfNeeded()
        try expectFindFits(bar: bar, field: field, in: terminal)
    }

    func expectFindFits(bar: TerminalFindControls, field: NSSearchField, in terminal: NSView)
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
        let (app, controller, window) = try HostedCommandWindow(.waitingForInput).openWindow()
        try app.openFind()
        let bar = try activeFindBar(in: controller.terminal)
        let field = try #require(findSearchField(in: bar))
        #expect(bar.settings == TerminalFindOptions())

        let options = [
            ("Match Case", TerminalFindOptions(caseSensitive: true)),
            ("Regular Expression", TerminalFindOptions(regex: true)),
            ("Whole Words", TerminalFindOptions(wholeWord: true)),
        ]
        for (title, expected) in options {
            try expectFindOption(title, in: field, bar: bar, expected: expected)
        }
        try chooseFindItem("Done", in: field)
        #expect(bar.isHidden)
        #expect(window.firstResponder === controller.terminal)
    }

    private func expectFindOption(
        _ title: String, in field: NSSearchField, bar: TerminalFindControls,
        expected: TerminalFindOptions
    ) throws {
        try chooseFindItem(title, in: field)
        #expect(bar.settings == expected)
        #expect(field.searchMenuTemplate?.item(withTitle: title)?.state == .on)
        try chooseFindItem(title, in: field)
        #expect(bar.settings == TerminalFindOptions())
        #expect(field.searchMenuTemplate?.item(withTitle: title)?.state == .off)
    }

    @Test(arguments: [nil, SplitDirection.right, .below], [false, true])
    func compactFindShowsFailuresAndClearsThemOnEdit(split: SplitDirection?, keyWindow: Bool)
        async throws
    {
        let (app, controller, window) = try AppFixture(.prompt("'q find-ready\\n'")).openWindow()
        try app.splitPane(split, in: controller)
        let terminal = controller.terminal
        let recorder = observeFindFeedback(in: terminal, keyWindow: keyWindow)
        try await eventually(terminal.visibleRowsText(0..<1), equals: ["q find-ready"])
        window.setFrame(NSRect(origin: window.frame.origin, size: window.minSize), display: true)
        #expect(window.frame.size == window.minSize)
        try app.press(.find, in: window)
        let bar = try activeFindBar(in: terminal)
        let field = try #require(findSearchField(in: bar))
        let editor = try #require(window.firstResponder as? NSTextView)
        try chooseFindItem("Regular Expression", in: field)
        #expect(visibleFindFeedback(in: bar).isEmpty)
        try await verifyFindFeedback(in: bar, editor: editor, app: app) { messages, step in
            recorder.expectMessages(keyWindow ? messages : [], in: window, step)
        }
        #expect(terminal.selectedPlainText == "q")
        recorder.expectMessages(keyWindow ? [invalidPatternMessage, "No matches"] : [], in: window)
    }

    private func verifyFindFeedback(
        in bar: TerminalFindControls, editor: NSTextView, app: AppFixture,
        checkAnnouncements: ([String], Comment) -> Void
    ) async throws {
        let terminal = try #require(bar.superview as? PrismTerminalView)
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
            try await terminal.waitForFind()
            messages += expected
            checkAnnouncements(messages, "After typing \(key)")
            if !expected.isEmpty {
                try app.type(.enter, in: editor)
                try await terminal.waitForFind()
                checkAnnouncements(messages, "After pressing Return for \(key)")
            }
            #expect(bar.window?.firstResponder === editor)
            try expectFeedback(expected, in: bar)
        }
    }

    private func expectFeedback(_ expected: [String], in bar: TerminalFindControls) throws {
        bar.window?.contentView?.layoutSubtreeIfNeeded()
        let field = try #require(findSearchField(in: bar))
        try expectFindFits(bar: bar, field: field, in: #require(bar.superview))
        let labels = visibleFindFeedback(in: bar)
        #expect(labels.compactMap { $0.cell?.accessibilityValue() as? String } == expected)
        for label in labels { try expectFindFeedbackFits(label, in: bar) }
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

    func findNavigationTerminal(in app: AppFixture) async throws -> PrismTerminalView {
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        try await terminal.expectVisibleLine("find-ready")
        return terminal
    }

    @Test
    func findMenuAndReturnNavigateAndEscapeRestoresPaneFocus() async throws {
        let app = AppFixture(findNavigationPlan).scoped()
        let terminal = try await findNavigationTerminal(in: app)
        let window = try #require(terminal.window)
        try app.press(.find, in: window)
        let bar = try activeFindBar(in: terminal)
        let field = try #require(findSearchField(in: bar))
        let editor = try #require(window.firstResponder as? NSTextView)
        #expect(!terminal.isAccessibilityFocused())
        editor.selectAll(nil)
        try app.type(.q, in: editor)
        try await verifyFindNavigation(field: field, editor: editor, terminal: terminal, app: app)
        try app.type(.escape, in: editor)
        #expect(bar.isHidden)
        #expect(window.firstResponder === terminal)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
    }

    func verifyFindNavigation(
        field: NSSearchField, editor: NSTextView, terminal: PrismTerminalView,
        app: AppFixture
    ) async throws {
        let matches = [0, 8, 17].map { NSRange(location: $0, length: 1) }
        let initial = terminal.accessibilitySelectedTextRange()
        let index = try #require(matches.firstIndex(of: initial))
        let nextMatch = matches[(index + 1) % matches.count]
        try chooseFindItem("Find Next", in: field)
        #expect(terminal.accessibilitySelectedTextRange() == nextMatch)
        try chooseFindItem("Find Previous", in: field)
        #expect(terminal.accessibilitySelectedTextRange() == initial)
        // Find reads Shift from NSApp.currentEvent. Send both keys through the application queue.
        let window = try #require(editor.window)
        let keys: [(NSEvent.ModifierFlags, NSRange)] = [([], nextMatch), (.shift, initial)]
        for (modifiers, expected) in keys {
            try #require(window.firstResponder === editor)
            let event = try app.keyEvent(
                "\r", keyCode: UInt16(kVK_Return), in: window, modifiers: modifiers)
            app.application.postEvent(event, atStart: true)
            try await eventually(terminal.accessibilitySelectedTextRange(), equals: expected)
        }
        let cell = try #require(field.cell as? NSSearchFieldCell)
        _ = cell.accessibilityPerformConfirm()
        #expect(terminal.accessibilitySelectedTextRange() == nextMatch)
    }
}

let findNavigationPlan = ShellLaunchPlan.prompt("'q first\\nq second\\nq third\\nfind-ready\\n'")

@MainActor
func visibleFindFeedback(in view: NSView) -> [NSTextField] {
    guard !view.isHidden else { return [] }
    if let label = view as? NSTextField, label.cell?.accessibilityRole() == .staticText {
        return [label]
    }
    return view.subviews.flatMap(visibleFindFeedback)
}
