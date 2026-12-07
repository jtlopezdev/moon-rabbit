import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func accessibilityReadsTerminalOutputAndSelection() async throws {
        let firstLine = "🌙 cafe\u{301}"
        let prompt = "Ready> "
        let app = AppFixture(
            shellFixture("printf '%s\\n%s' '\(firstLine)' '\(prompt)'; IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        try await waitFor("the accessibility fixture to print its prompt") {
            accessibilityOutput(terminal).contains("Ready>")
        }

        expectAccessibleText(in: terminal, firstLine: firstLine, prompt: prompt)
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
        let edit = try #require(app.application.mainMenu?.item(withTitle: "Edit")?.submenu)
        let item = try #require(edit.item(withTitle: "Select All"))
        let action = try #require(item.action)
        let responder = try #require(controller.window?.firstResponder)
        // The test host can be in the background when AppKit dispatches this action.
        try #require(app.application.sendAction(action, to: responder, from: item))
    }

    private func expectAccessibleText(
        in terminal: LocalProcessTerminalView, firstLine: String, prompt: String
    ) {
        let document = firstLine + "\n" + prompt
        let firstLineRange = NSRange(location: 0, length: firstLine.utf16.count + 1)
        #expect(terminal.isAccessibilityElement())
        #expect(terminal.accessibilityRole() == .textArea)
        #expect(terminal.accessibilityValue() as? String == document)
        #expect(terminal.accessibilityNumberOfCharacters() == document.utf16.count)
        #expect(terminal.accessibilityRange(forLine: 0) == firstLineRange)
        #expect(terminal.accessibilityString(for: firstLineRange) == firstLine + "\n")
        #expect(terminal.accessibilityLine(for: firstLineRange.length) == 1)
        #expect(terminal.accessibilityRange(for: 1) == NSRange(location: 0, length: 2))
        let accent = NSRange(location: firstLine.utf16.count - 2, length: 2)
        #expect(terminal.accessibilityRange(for: accent.location + 1) == accent)
        #expect(terminal.accessibilityInsertionPointLineNumber() == 1)
        #expect(terminal.accessibilityVisibleCharacterRange().length == document.utf16.count)
        #expect(terminal.accessibilityString(for: NSRange(location: 1, length: .max)) == nil)
        #expect(terminal.accessibilityRange(forLine: 2).location == NSNotFound)
    }

    @Test
    func accessibilityFollowsTheNativePaneFocusShortcut() throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let left = controller.terminal
        let right = try app.splitRight(in: controller)
        window.makeKeyAndOrderFront(nil)

        #expect(window.accessibilityFocusedUIElement as? NSView === right)
        #expect(right.isAccessibilityFocused())
        #expect(!left.isAccessibilityFocused())

        try app.pressFocusPaneShortcut(in: window)
        #expect(window.accessibilityFocusedUIElement as? NSView === left)
        #expect(left.isAccessibilityFocused())
        #expect(!right.isAccessibilityFocused())
    }

    @Test
    func accessibilityMapsWrappedTextToScreenCells() async throws {
        let app = AppFixture(
            shellFixture(
                #"/bin/stty -echo || exit 1; printf 'ready> '; IFS= read -r text; printf '\r\033[2K%s\nend> ' "$text"; IFS= read -r line"#
            ))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first).terminal
        try await waitFor("the fixture to accept its wrapped line") {
            accessibilityOutput(terminal).contains("ready>")
        }
        let viewport = try #require(terminal.terminalContentSnapshot(region: .viewport))
        let line = "🌙" + String(repeating: "a", count: viewport.dimensions.cols + 1)
        terminal.send(txt: line + "\n")
        try await waitFor("the fixture to print its wrapped line") {
            accessibilityOutput(terminal).contains("end>")
        }

        let lineRange = NSRange(location: 0, length: line.utf16.count + 1)
        #expect(terminal.accessibilityRange(forLine: 0) == lineRange)
        #expect(terminal.accessibilityString(for: lineRange) == line + "\n")
        expectAccessibleCellFrames(in: terminal, columns: viewport.dimensions.cols)
    }

    @Test
    func accessibilityReflectsScrollbackAndAlternateScreenChanges() async throws {
        let app = AppFixture(shellFixture(accessibilityScreenFixture))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first).terminal
        try await waitFor("the live prompt") { accessibilityOutput(terminal).contains("live>") }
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
        try await waitFor("the restored prompt") {
            accessibilityOutput(terminal).contains("restored>")
        }
        let restored = try #require(terminal.accessibilityValue() as? String)
        #expect(restored.contains("live>") && restored.hasSuffix("restored> "))
        #expect(!restored.contains("alternate only"))
    }

    @Test
    func accessibilityLocatesBidirectionalTextInVisualOrder() async throws {
        let text = "start אבג end"
        let app = AppFixture(shellFixture("printf '%s' '\(text)'; IFS= read -r line"))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first).terminal
        try await waitFor("the mixed-direction line") {
            accessibilityOutput(terminal).contains(text)
        }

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
        let app = AppFixture(
            shellFixture(#"printf 'before \033[8m🌙x\033[28m after'; IFS= read -r line"#))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first).terminal
        try await waitFor("the line containing concealed cells") {
            accessibilityOutput(terminal).contains("after")
        }
        #expect(terminal.accessibilityValue() as? String == "before     after")
        terminal.selectAll(nil)
        #expect(terminal.accessibilitySelectedText() == "before     after")
    }

    @Test
    func accessibilityReportsNativeBlockSelectionAsSeparateRanges() async throws {
        let app = AppFixture(shellFixture(#"printf 'abcde\nABCDE'; IFS= read -r line"#))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        try await waitFor("the two rows for block selection") {
            accessibilityOutput(terminal).contains("ABCDE")
        }

        let first = NSRange(location: 1, length: 2)
        let second = NSRange(location: 7, length: 2)
        try selectAccessibilityBlock(in: terminal, start: first.location, end: NSMaxRange(second))
        #expect(terminal.accessibilitySelectedTextRange() == first)
        #expect(terminal.accessibilitySelectedTextRanges()?.map(\.rangeValue) == [first, second])
        #expect(terminal.accessibilitySelectedText() == "bc\nBC")
    }

    private func selectAccessibilityBlock(
        in terminal: LocalProcessTerminalView, start: Int, end: Int
    )
        throws
    {
        let window = try #require(terminal.window)
        let events: [(NSEvent.EventType, Int, (NSEvent) -> Void)] = [
            (.leftMouseDown, start, terminal.mouseDown),
            (.leftMouseDragged, end, terminal.mouseDragged),
            (.leftMouseUp, end, terminal.mouseUp),
        ]
        for (type, index, handle) in events {
            let frame = terminal.accessibilityFrame(for: NSRange(location: index, length: 1))
            try #require(!frame.isEmpty)
            let position = window.convertPoint(fromScreen: NSPoint(x: frame.midX, y: frame.midY))
            let event = try #require(
                NSEvent.mouseEvent(
                    with: type, location: position, modifierFlags: .option, timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                    pressure: 0))
            handle(event)
        }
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

    private func expectAccessibleCellFrames(in terminal: LocalProcessTerminalView, columns: Int) {
        let wide = terminal.accessibilityFrame(for: NSRange(location: 0, length: 2))
        let narrow = terminal.accessibilityFrame(for: NSRange(location: 2, length: 1))
        let wrapped = terminal.accessibilityFrame(for: NSRange(location: columns, length: 1))
        let area = terminal.accessibilityFrame()
        #expect(!wide.isEmpty && area.contains(wide))
        #expect(abs(wide.width - 2 * narrow.width) < 0.01)
        #expect(abs(wide.maxX - narrow.minX) < 0.01)
        #expect(abs(wide.minX - wrapped.minX) < 0.01)
        #expect(abs(wide.minY - wrapped.maxY) < 0.01)
        let midpoint = NSPoint(x: wide.midX, y: wide.midY)
        #expect(terminal.accessibilityRange(for: midpoint) == NSRange(location: 0, length: 2))
    }

    private func accessibilityOutput(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
    }
}
