@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func accessibilityReadsTerminalOutputAndSelection() async throws {
        let firstLine = "🌙 cafe\u{301}"
        let prompt = "Ready> "
        let (app, controller) = try AppFixture(.prompt("'%s\\n%s' '\(firstLine)' '\(prompt)'"))
            .openController()
        let terminal = controller.terminal
        try await expectOutput("Ready> ", in: terminal.transcript)

        terminal.expectAccessibleText(firstLine: firstLine, prompt: prompt)
        terminal.select(0..<2)
        #expect(terminal.accessibilitySelectedText() == "🌙")
        #expect(terminal.accessibilitySelectedTextRange() == NSRange(location: 0, length: 2))

        try selectAllThroughMenu(in: controller, app: app)
        #expect(terminal.accessibilitySelectedText() == terminal.accessibilityValue())
        #expect(
            !terminal.isAccessibilitySelectorAllowed(#selector(NSView.setAccessibilityValue(_:))))
        #expect(
            !terminal.isAccessibilitySelectorAllowed(
                #selector(NSView.setAccessibilitySelectedText(_:))))
    }

    private func selectAllThroughMenu(in controller: TerminalWindowController, app: AppFixture)
        throws
    {
        let item = try app.item("Select All", in: "Edit")
        let action = try #require(item.action)
        let responder = try #require(controller.window?.firstResponder)
        // The test host can be in the background when AppKit dispatches this action.
        try #require(app.application.sendAction(action, to: responder, from: item))
    }

    @Test
    func accessibilityFollowsTheNativePaneFocusShortcut() throws {
        let (app, _, window, left, right) = try AppFixture(.waitingForInput).openSplit()
        window.makeKeyAndOrderFront(nil)

        #expect(window.accessibilityFocusedUIElement as? NSView === right)
        #expect(right.isAccessibilityFocused())
        #expect(!left.isAccessibilityFocused())

        try app.press(.focusOtherPane, in: window)
        #expect(window.accessibilityFocusedUIElement as? NSView === left)
        #expect(left.isAccessibilityFocused())
        #expect(!right.isAccessibilityFocused())
    }

    @Test
    func accessibilityMapsWrappedTextToScreenCells() async throws {
        let terminal = try HostedPrism(
            #"/bin/stty -echo || exit 1; printf 'ready> '; IFS= read -r text; printf '\r\033[2K%s\nend> ' "$text"; IFS= read -r line"#
        ).scoped().terminal
        try await expectOutput("ready>", in: terminal.transcript)
        let line = "🌙" + String(repeating: "a", count: terminal.columns + 1)
        terminal.send(txt: line + "\n")
        try await expectOutput("end>", in: terminal.transcript)

        let lineRange = NSRange(location: 0, length: line.utf16.count + 1)
        #expect(terminal.accessibilityRange(forLine: 0) == lineRange)
        #expect(terminal.accessibilityString(for: lineRange) == line + "\n")
        terminal.expectAccessibleCellFrames(columns: terminal.columns)
    }

    @Test
    func accessibilityReflectsScrollbackAndAlternateScreenChanges() async throws {
        let terminal = try HostedPrism(accessibilityScreenFixture).scoped().terminal
        try await expectOutput("live> ", in: terminal.transcript)
        #expect(terminal.accessibleOutput?.hasSuffix("live> ") == true)

        terminal.session.scroll(by: .max)
        let history = try #require(terminal.accessibleOutput)
        #expect(history.hasPrefix("archive:000\n") && !history.contains("live>"))
        #expect(terminal.session.machine.cursor == nil)
        #expect(terminal.accessibilityInsertionPointLineNumber() == 0)

        terminal.session.scroll(by: .min)
        terminal.send(txt: "alternate\n")
        try await waitFor("the alternate screen") {
            terminal.session.alternate && terminal.session.machine.cursor == nil
                && terminal.visibleLines.first == "alternate only"
        }
        #expect(terminal.accessibleOutput == "alternate only")
        #expect(terminal.session.machine.cursor == nil)
        #expect(terminal.accessibilityInsertionPointLineNumber() == 0)

        terminal.send(txt: "resume\n")
        try await expectOutput("restored> ", in: terminal.transcript)
        let restored = try #require(terminal.accessibleOutput)
        #expect(restored.contains("live>") && restored.hasSuffix("restored> "))
        #expect(!restored.contains("alternate only"))
    }

    @Test
    func accessibilityLocatesBidirectionalTextInVisualOrder() async throws {
        let text = "start אבג end"
        let terminal = try HostedPrism("printf '%s' '\(text)'; IFS= read -r line").scoped()
            .terminal
        try await expectOutput(text, in: terminal.transcript)

        let aleph = NSRange(location: 6, length: 1)
        let gimel = NSRange(location: 8, length: 1)
        let first = terminal.accessibilityFrame(for: aleph)
        let third = terminal.accessibilityFrame(for: gimel)
        #expect(terminal.accessibleOutput == text)
        #expect(first.minX > third.minX)
        #expect(terminal.accessibilityRange(for: NSPoint(x: first.midX, y: first.midY)) == aleph)
    }

    @Test
    func accessibilityMasksConcealedTerminalText() async throws {
        let terminal = try HostedPrism(
            #"printf 'before \033[8m🌙x\033[28m after'; IFS= read -r line"#
        ).scoped().terminal
        try await expectOutput("after", in: terminal.transcript)
        #expect(terminal.accessibleOutput == "before     after")
        terminal.selectAll(nil)
        #expect(terminal.accessibilitySelectedText() == terminal.accessibilityValue())
    }

    @Test
    func accessibilityReportsNativeBlockSelectionAsSeparateRanges() async throws {
        let fixture = try PrismDragFixture().scoped()
        fixture.session.launch(.prompt(#"'abcde\nABCDE'"#))
        let terminal = fixture.view
        try await expectOutput("ABCDE", in: terminal.transcript)

        let first = NSRange(location: 1, length: 2)
        let second = NSRange(location: 7, length: 2)
        let cell = try terminal.selectionCellSize()
        try fixture.window.drag(
            terminal, from: NSPoint(x: cell.width + 1, y: cell.height / 2),
            to: NSPoint(x: 3 * cell.width - 1, y: 1.5 * cell.height), modifiers: .option)
        #expect(terminal.accessibilitySelectedTextRange() == first)
        #expect(terminal.accessibilitySelectedTextRanges()?.map(\.rangeValue) == [first, second])
        #expect(terminal.accessibilitySelectedText() == "bc\nBC")
    }

    private var accessibilityScreenFixture: String {
        #"""
        /bin/stty -echo || exit 1
        row=0
        while [ "$row" -lt 200 ]; do printf 'archive:%03d\n' "$row"; row=$((row + 1)); done
        printf 'live> '
        IFS= read -r line
        printf '\033[?1049h\033[Halternate only\033[?25l\033[8;13H'
        IFS= read -r line
        printf '\033[?1049l\033[?25h\nrestored> '
        IFS= read -r line
        """#
    }
}

extension PrismTerminalView {
    // Empty grid rows are visible to accessibility. For a child marker check,
    // remove only the trailing row separators, never printed spaces.
    var accessibleOutput: String? {
        guard var text = accessibilityValue() else { return nil }
        while text.last == "\n" { text.removeLast() }
        return text
    }

    fileprivate func expectAccessibleText(firstLine: String, prompt: String) {
        let document = firstLine + "\n" + prompt + String(repeating: "\n", count: rows - 2)
        let firstLineRange = NSRange(location: 0, length: firstLine.utf16.count + 1)
        #expect(isAccessibilityElement())
        #expect(accessibilityRole() == .textArea)
        #expect(accessibilityValue() == document)
        #expect(accessibilityNumberOfCharacters() == document.utf16.count)
        #expect(accessibilityRange(forLine: 0) == firstLineRange)
        #expect(accessibilityString(for: firstLineRange) == firstLine + "\n")
        #expect(accessibilityLine(for: firstLineRange.length) == 1)
        #expect(accessibilityRange(for: 1) == NSRange(location: 0, length: 2))
        let accent = NSRange(location: firstLine.utf16.count - 2, length: 2)
        #expect(accessibilityRange(for: accent.location + 1) == accent)
        #expect(accessibilityInsertionPointLineNumber() == 0)
        #expect(session.machine.cursor?.row == 1 && session.machine.cursor?.column == prompt.count)
        #expect(accessibilityVisibleCharacterRange().length == document.utf16.count)
        #expect(accessibilityString(for: NSRange(location: 1, length: .max)) == nil)
        #expect(accessibilityRange(forLine: rows).location == NSNotFound)
    }

    fileprivate func expectAccessibleCellFrames(columns: Int) {
        let wide = accessibilityFrame(for: NSRange(location: 0, length: 2))
        let narrow = accessibilityFrame(for: NSRange(location: 2, length: 1))
        let wrapped = accessibilityFrame(for: NSRange(location: columns, length: 1))
        let area = accessibilityFrame()
        #expect(!wide.isEmpty && area.contains(wide))
        #expect(abs(wide.width - 2 * narrow.width) < 1)
        #expect(abs(wide.maxX - narrow.minX) < 1)
        #expect(abs(wide.minX - wrapped.minX) < 1)
        #expect(abs(wide.minY - wrapped.maxY) < 1)
        let midpoint = NSPoint(x: wide.midX, y: wide.midY)
        #expect(accessibilityRange(for: midpoint) == NSRange(location: 0, length: 2))
    }
}
