import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func lastFailedCommandFindsNewestFailureAfterWindowReflow() async throws {
        let app = AppFixture(failedCommandHistory)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        try await waitFor("history fixture completes") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains("history-ready")
        }
        let originalColumns = terminal.terminalDimensions.cols
        window.setContentSize(NSSize(width: window.minSize.width, height: 400))
        try await waitFor("command lines reflow") {
            terminal.terminalDimensions.cols < originalColumns
        }

        for _ in 0..<2 {
            try app.performHistoryItem("Jump to Last Failed Command")
            #expect(terminal.visibleRowsText(0..<1).first?.hasPrefix("latest-failure> ") == true)
        }
    }

    private var failedCommandHistory: ShellLaunchPlan {
        shellFixture(
            #"""
            command_history() {
                printf '\033]133;A;aid=shell\007%s> \033]133;B\007' "$1"
                printf 'a-command-with-a-long-argument-%080d\n' 0
                printf '\033]133;C\007'
                for i in $(/usr/bin/jot 75); do printf '%s-output-%s\n' "$1" "$i"; done
                printf '\033]133;D;%s\007' "$2"
            }
            command_history older-failure '17;aid=shell'
            command_history latest-failure '255;aid=shell'
            printf '\033]133;D;0;aid=shell\007'
            command_history newer-success 0
            command_history unknown-status '+1;aid=shell'
            printf '\033]133;A\007history-ready\n'
            IFS= read -r line
            """#)
    }

    @Test
    func promptMenuItemsMoveBetweenMarkedRows() async throws {
        let app = AppFixture(promptHistory)
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        try await waitForPromptHistory(in: terminal)

        try app.performHistoryItem("Previous Prompt")
        #expect(terminal.visibleRowsText(0..<1) == ["second-prompt> command"])
        try app.performHistoryItem("Previous Prompt")
        #expect(terminal.visibleRowsText(0..<1) == ["first-prompt> command"])
        try app.performHistoryItem("Previous Prompt")
        #expect(terminal.visibleRowsText(0..<1) == ["first-prompt> command"])
        try app.performHistoryItem("Next Prompt")
        #expect(terminal.visibleRowsText(0..<1) == ["second-prompt> command"])
    }

    @Test
    func promptShortcutsMoveOnlyTheFocusedSplit() async throws {
        let app = AppFixture(promptHistory)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let original = controller.terminal
        let focused = try app.splitRight(in: controller)
        try await waitForPromptHistory(in: original)
        try await waitForPromptHistory(in: focused)
        let originalTopRow = original.visibleRowsText(0..<1)

        try app.type("\u{F700}", keyCode: 126, in: focused, modifiers: .command)
        #expect(focused.visibleRowsText(0..<1) == ["second-prompt> command"])
        try app.press("\u{F700}", keyCode: 126, in: window)
        #expect(focused.visibleRowsText(0..<1) == ["first-prompt> command"])
        try app.press("\u{F701}", keyCode: 125, in: window)
        #expect(focused.visibleRowsText(0..<1) == ["second-prompt> command"])
        #expect(original.visibleRowsText(0..<1) == originalTopRow)
        #expect(window.firstResponder === focused)
    }

    @Test
    func promptShortcutLeavesFindFieldFocused() async throws {
        let app = AppFixture(promptHistory)
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(terminal.window)
        try await waitForPromptHistory(in: terminal)
        try app.press("f", keyCode: 3, in: window)
        let editor = try #require(window.firstResponder as? NSTextView)
        let topRow = terminal.visibleRowsText(0..<1)

        try expectPromptShortcutHandled(false, in: window, app: app)
        try app.type("\u{F700}", keyCode: 126, in: editor, modifiers: .command)
        #expect(window.firstResponder === editor)
        #expect(terminal.visibleRowsText(0..<1) == topRow)
    }

    @Test
    func promptShortcutLeavesAlternateScreenAlone() async throws {
        let app = AppFixture(promptHistory)
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(terminal.window)
        try await waitForPromptHistory(in: terminal)
        terminal.send(txt: "alternate\n")
        try await waitFor("the fixture enters the alternate screen") {
            terminal.visibleRowsText(0..<1) == ["alternate screen"]
        }

        try expectPromptShortcutHandled(false, in: window, app: app)
        try app.type("\u{F700}", keyCode: 126, in: terminal, modifiers: .command)
        terminal.send(txt: "\n")
        try await waitFor("the fullscreen child receives Command-Up") {
            terminal.visibleRowsText(0..<1) == ["received Kitty Up"]
        }
        terminal.send(txt: "\n")
        try await waitForPromptHistory(in: terminal)
        try expectPromptShortcutHandled(true, in: window, app: app)
        #expect(terminal.visibleRowsText(0..<1) == ["second-prompt> command"])
    }

    private var promptHistory: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo || exit 1
            for name in first second; do
                printf '\033]133;A\007%s-prompt> \033]133;B\007command\n' "$name"
                printf '\033]133;C\007'
                for line in $(/usr/bin/jot 100); do printf '%s-output-%s\n' "$name" "$line"; done
                printf '\033]133;D;0\007'
            done
            printf '\033]133;A\007history-ready\n'
            if IFS= read -r line && [ "$line" = alternate ]; then
                printf '\033[?1049h\033[Halternate screen\n\033[>1u'
                IFS= read -r line
                if [ "$line" = "$(printf '\033[1;9A')" ]; then
                    printf '\033[Hreceived Kitty Up\n'
                fi
                IFS= read -r line
                printf '\033[<u\033[?1049l'
                IFS= read -r line
            fi
            """#)
    }

    private func waitForPromptHistory(in terminal: LocalProcessTerminalView) async throws {
        try await waitFor("current prompt at the bottom") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains("history-ready")
        }
    }

    private func expectPromptShortcutHandled(
        _ handled: Bool, in window: NSWindow, app: AppFixture
    ) throws {
        let event = try app.keyEvent("\u{F700}", keyCode: 126, in: window, modifiers: .command)
        let menu = try #require(app.application.mainMenu)
        #expect(menu.performKeyEquivalent(with: event) == handled)
    }

    @Test
    func selectLastCommandOutputTargetsOnlyTheActiveTab() async throws {
        let app = AppFixture(
            shellFixture(
                #"""
                printf '\033]133;A\007prompt> \033]133;B\007first-command\n'
                printf '\033]133;C\007old-output\n\033]133;D;0\007'
                printf '\033]133;A\007prompt> \033]133;B\007second-command\n'
                printf '\033]133;C\007first-line\n\nlast-line\n\033]133;D;0\007'
                printf '\033]133;A\007history-ready\n'
                IFS= read -r line
                """#))
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        try app.press("t", keyCode: 17, in: window)
        let tab = try #require(app.delegate.controllers.last)
        try #require(tab !== first)
        try await waitFor("current prompt in both tabs") {
            [first, tab].allSatisfy {
                String(decoding: $0.terminal.getBufferAsData(), as: UTF8.self)
                    .contains("history-ready")
            }
        }

        try app.performHistoryItem("Select Last Command Output")
        #expect(tab.terminal.getSelection() == "first-line\n\nlast-line")
        #expect(first.terminal.getSelection() == nil)
    }

    @Test
    func historyMenuPreservesPlainOutputAndSelection() async throws {
        let app = AppFixture(
            shellFixture(
                #"""
                for line in $(/usr/bin/jot 160); do printf 'plain-output-%s\n' "$line"; done
                IFS= read -r line
                """#))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        try await waitFor("plain output") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows)
                .contains("plain-output-160")
        }
        terminal.scrollTo(row: 40)
        terminal.setSelectionRange(
            start: Position(col: 0, row: 40), end: Position(col: 5, row: 40))

        try app.performHistoryItem("Previous Prompt")
        #expect(terminal.visibleRowsText(0..<1) == ["plain-output-41"])
        try app.performHistoryItem("Next Prompt")
        #expect(terminal.visibleRowsText(0..<1) == ["plain-output-41"])
        try app.performHistoryItem("Select Last Command Output")
        #expect(terminal.getSelection() == "plain")
        try app.performHistoryItem("Jump to Last Failed Command")
        #expect(terminal.visibleRowsText(0..<1) == ["plain-output-41"])
        #expect(terminal.getSelection() == "plain")
    }
}

extension AppFixture {
    func performHistoryItem(_ title: String) throws {
        let menu = try #require(application.mainMenu?.item(withTitle: "View")?.submenu)
        let item = try #require(menu.item(withTitle: title))
        let action = try #require(item.action)
        try #require(application.sendAction(action, to: item.target, from: item))
    }
}
