import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func accessibilityReadsTerminalOutputAndSelection() async throws {
        let firstLine = "🌙 cafe\u{301}"
        let prompt = "Ready> "
        let (app, controller) = try AppFixture(.prompt("'%s\\n%s' '\(firstLine)' '\(prompt)'"))
            .openController()
        let terminal = controller.terminal
        try await expectOutput("Ready>", in: terminal.transcript)

        terminal.expectAccessibleText(firstLine: firstLine, prompt: prompt)
        terminal.setSelectionRange(start: Position(col: 0, row: 0), end: Position(col: 2, row: 0))
        #expect(terminal.accessibilitySelectedText() == "🌙")
        #expect(terminal.accessibilitySelectedTextRange() == NSRange(location: 0, length: 2))

        try selectAllThroughMenu(in: controller, app: app)
        #expect(terminal.accessibilitySelectedText() == firstLine + "\n" + prompt)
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
        let terminal = try HostedSwiftTerm(
            #"/bin/stty -echo || exit 1; printf 'ready> '; IFS= read -r text; printf '\r\033[2K%s\nend> ' "$text"; IFS= read -r line"#
        ).scoped().terminal
        try await expectOutput("ready>", in: terminal.transcript)
        let viewport = try #require(terminal.terminalContentSnapshot(region: .viewport))
        let line = "🌙" + String(repeating: "a", count: viewport.dimensions.cols + 1)
        terminal.send(txt: line + "\n")
        try await expectOutput("end>", in: terminal.transcript)

        let lineRange = NSRange(location: 0, length: line.utf16.count + 1)
        #expect(terminal.accessibilityRange(forLine: 0) == lineRange)
        #expect(terminal.accessibilityString(for: lineRange) == line + "\n")
        terminal.expectAccessibleCellFrames(columns: viewport.dimensions.cols)
    }

    @Test
    func accessibilityReflectsScrollbackAndAlternateScreenChanges() async throws {
        let terminal = try HostedSwiftTerm(accessibilityScreenFixture).scoped().terminal
        try await expectOutput("live>", in: terminal.transcript)
        #expect((terminal.accessibilityValue() as? String)?.hasSuffix("live> ") == true)

        terminal.scrollTo(row: 0)
        let history = try #require(terminal.accessibilityValue() as? String)
        #expect(history.hasPrefix("archive:000\n") && !history.contains("live>"))
        #expect(terminal.accessibilityInsertionPointLineNumber() == NSNotFound)

        terminal.scrollTo(row: .max)
        terminal.send(txt: "alternate\n")
        try await waitFor("the alternate screen") {
            let viewport = terminal.terminalContentSnapshot(region: .viewport)
            return viewport?.rows.first?.text == "alternate only" && viewport?.cursorColumn == 12
        }
        #expect(terminal.accessibilityValue() as? String == "alternate only")
        #expect(terminal.accessibilityInsertionPointLineNumber() == NSNotFound)

        terminal.send(txt: "resume\n")
        try await expectOutput("restored>", in: terminal.transcript)
        let restored = try #require(terminal.accessibilityValue() as? String)
        #expect(restored.contains("live>") && restored.hasSuffix("restored> "))
        #expect(!restored.contains("alternate only"))
    }

    @Test
    func accessibilityLocatesBidirectionalTextInVisualOrder() async throws {
        let text = "start אבג end"
        let terminal = try HostedSwiftTerm("printf '%s' '\(text)'; IFS= read -r line").scoped()
            .terminal
        try await expectOutput(text, in: terminal.transcript)

        let aleph = NSRange(location: 6, length: 1)
        let gimel = NSRange(location: 8, length: 1)
        let first = terminal.accessibilityFrame(for: aleph)
        let third = terminal.accessibilityFrame(for: gimel)
        #expect(terminal.accessibilityValue() as? String == text)
        #expect(first.minX > third.minX)
        #expect(terminal.accessibilityRange(for: NSPoint(x: first.midX, y: first.midY)) == aleph)
    }

    @Test
    func accessibilityMasksConcealedTerminalText() async throws {
        let terminal = try HostedSwiftTerm(
            #"printf 'before \033[8m🌙x\033[28m after'; IFS= read -r line"#
        ).scoped().terminal
        try await expectOutput("after", in: terminal.transcript)
        #expect(terminal.accessibilityValue() as? String == "before     after")
        terminal.selectAll(nil)
        #expect(terminal.accessibilitySelectedText() == "before     after")
    }

    @Test
    func accessibilityReportsNativeBlockSelectionAsSeparateRanges() async throws {
        let terminal = try HostedSwiftTerm(#"printf 'abcde\nABCDE'; IFS= read -r line"#).scoped()
            .terminal
        try await expectOutput("ABCDE", in: terminal.transcript)

        let first = NSRange(location: 1, length: 2)
        let second = NSRange(location: 7, length: 2)
        try terminal.selectAccessibilityBlock(start: first.location, end: NSMaxRange(second))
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

extension LocalProcessTerminalView {
    fileprivate func expectAccessibleText(firstLine: String, prompt: String) {
        let document = firstLine + "\n" + prompt
        let firstLineRange = NSRange(location: 0, length: firstLine.utf16.count + 1)
        #expect(isAccessibilityElement())
        #expect(accessibilityRole() == .textArea)
        #expect(accessibilityValue() as? String == document)
        #expect(accessibilityNumberOfCharacters() == document.utf16.count)
        #expect(accessibilityRange(forLine: 0) == firstLineRange)
        #expect(accessibilityString(for: firstLineRange) == firstLine + "\n")
        #expect(accessibilityLine(for: firstLineRange.length) == 1)
        #expect(accessibilityRange(for: 1) == NSRange(location: 0, length: 2))
        let accent = NSRange(location: firstLine.utf16.count - 2, length: 2)
        #expect(accessibilityRange(for: accent.location + 1) == accent)
        #expect(accessibilityInsertionPointLineNumber() == 1)
        #expect(accessibilityVisibleCharacterRange().length == document.utf16.count)
        #expect(accessibilityString(for: NSRange(location: 1, length: .max)) == nil)
        #expect(accessibilityRange(forLine: 2).location == NSNotFound)
    }

    fileprivate func selectAccessibilityBlock(start: Int, end: Int) throws {
        let window = try #require(self.window)
        func center(at index: Int) throws -> NSPoint {
            let frame = accessibilityFrame(for: NSRange(location: index, length: 1))
            try #require(!frame.isEmpty)
            let point = window.convertPoint(fromScreen: NSPoint(x: frame.midX, y: frame.midY))
            return convert(point, from: nil)
        }
        try dragSelection(from: center(at: start), to: center(at: end), modifiers: .option)
    }

    fileprivate func expectAccessibleCellFrames(columns: Int) {
        let wide = accessibilityFrame(for: NSRange(location: 0, length: 2))
        let narrow = accessibilityFrame(for: NSRange(location: 2, length: 1))
        let wrapped = accessibilityFrame(for: NSRange(location: columns, length: 1))
        let area = accessibilityFrame()
        #expect(!wide.isEmpty && area.contains(wide))
        #expect(abs(wide.width - 2 * narrow.width) < 0.01)
        #expect(abs(wide.maxX - narrow.minX) < 0.01)
        #expect(abs(wide.minX - wrapped.minX) < 0.01)
        #expect(abs(wide.minY - wrapped.maxY) < 0.01)
        let midpoint = NSPoint(x: wide.midX, y: wide.midY)
        #expect(accessibilityRange(for: midpoint) == NSRange(location: 0, length: 2))
    }
}
