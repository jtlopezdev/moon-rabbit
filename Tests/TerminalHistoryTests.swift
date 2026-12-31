// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func lastFailedCommandFindsNewestFailureAfterWindowReflow() async throws {
        let (app, controller, window) = try HostedCommandWindow(failedCommandHistory).openWindow()
        let terminal = controller.terminal
        try await terminal.expectVisibleLine("history-ready")
        let originalColumns = terminal.terminalDimensions.cols
        window.setContentSize(NSSize(width: window.minSize.width, height: 400))
        try await eventually(terminal.terminalDimensions.cols < originalColumns)

        for _ in 0..<2 {
            try app.command("Jump to Last Failed Command", in: "View").activate {
                terminal.visibleRowsText(0..<1).first?.hasPrefix("latest-failure> ") == true
            }
        }
    }

    @Test
    func promptMenuItemsMoveBetweenMarkedRows() async throws {
        let app = try HostedCommandWindow(promptHistory).scoped()
        let terminal = app.controller.terminal
        try await terminal.waitForPromptHistory()

        try app.command("Previous Prompt", in: "View").activate {
            terminal.visibleRowsText(0..<1) == ["second-prompt> command"]
        }
        try app.command("Previous Prompt", in: "View").activate {
            terminal.visibleRowsText(0..<1) == ["first-prompt> command"]
        }
        try app.command("Previous Prompt", in: "View").activate {
            terminal.visibleRowsText(0..<1) == ["first-prompt> command"]
        }
        try app.command("Next Prompt", in: "View").activate {
            terminal.visibleRowsText(0..<1) == ["second-prompt> command"]
        }
    }

    @Test
    func promptShortcutsMoveOnlyTheFocusedSplit() async throws {
        let (app, _, window, original, focused) = try AppFixture(promptHistory).openSplit()
        try await original.waitForPromptHistory()
        try await focused.waitForPromptHistory()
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
        let (app, terminal) = try AppFixture(promptHistory).openTerminal()
        let window = try #require(terminal.window)
        try await terminal.waitForPromptHistory()
        try app.press(.find, in: window)
        let editor = try #require(window.firstResponder as? NSTextView)
        let topRow = terminal.visibleRowsText(0..<1)

        try expectPromptShortcutHandled(false, in: window, app: app)
        try app.type("\u{F700}", keyCode: 126, in: editor, modifiers: .command)
        #expect(window.firstResponder === editor)
        #expect(terminal.visibleRowsText(0..<1) == topRow)
    }

    @Test
    func promptShortcutLeavesAlternateScreenAlone() async throws {
        let (app, terminal) = try AppFixture(promptHistory).openTerminal()
        let window = try #require(terminal.window)
        try await terminal.waitForPromptHistory()
        terminal.send(txt: "alternate\n")
        try await eventually(terminal.visibleRowsText(0..<1), equals: ["alternate screen"])

        try expectPromptShortcutHandled(false, in: window, app: app)
        try app.type("\u{F700}", keyCode: 126, in: terminal, modifiers: .command)
        terminal.send(txt: "\n")
        try await eventually(terminal.visibleRowsText(0..<1), equals: ["received Kitty Up"])
        terminal.send(txt: "\n")
        try await terminal.waitForPromptHistory()
        try expectPromptShortcutHandled(true, in: window, app: app)
        #expect(terminal.visibleRowsText(0..<1) == ["second-prompt> command"])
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
        let (app, first, window) = try AppFixture(
            shellFixture(
                #"""
                printf '\033]133;A\007prompt> \033]133;B\007first-command\n'
                printf '\033]133;C\007old-output\n\033]133;D;0\007'
                printf '\033]133;A\007prompt> \033]133;B\007second-command\n'
                printf '\033]133;C\007first-line\n\nlast-line\n\033]133;D;0\007'
                printf '\033]133;A\007history-ready\n'
                IFS= read -r line
                """#)
        ).openWindow()
        let tab = try app.open(.newTab, in: window)
        try #require(tab !== first)
        try await waitFor("current prompt in both tabs") {
            [first, tab].allSatisfy {
                $0.terminal.transcript.contains("history-ready")
            }
        }

        try app.performHistoryItem("Select Last Command Output")
        #expect(tab.terminal.getSelection() == "first-line\n\nlast-line")
        #expect(first.terminal.getSelection() == nil)
    }

    @Test
    func historyMenuPreservesPlainOutputAndSelection() async throws {
        let app = try HostedCommandWindow(
            shellFixture(
                #"""
                for line in $(/usr/bin/jot 160); do printf 'plain-output-%s\n' "$line"; done
                IFS= read -r line
                """#)
        ).scoped()
        let terminal = app.controller.terminal
        try await terminal.expectVisibleLine("plain-output-160")
        terminal.scrollTo(row: 40)
        terminal.setSelectionRange(
            start: Position(col: 0, row: 40), end: Position(col: 5, row: 40))

        for title in [
            "Previous Prompt", "Next Prompt", "Select Last Command Output",
            "Jump to Last Failed Command",
        ] {
            try app.command(title, in: "View").activate {
                terminal.visibleRowsText(0..<1) == ["plain-output-41"]
                    && terminal.getSelection() == "plain"
            }
        }
        #expect(terminal.getSelection() == "plain")
    }
}

extension AppFixture {
    func performHistoryItem(_ title: String) throws {
        try dispatch(item(title, in: "View"))
    }
}

extension TerminalWindowTests {
    @Test
    func promptShortcutCannotScrollAnotherWindow() async throws {
        let (app, first) = try AppFixture(promptHistory).openTerminal()
        let firstWindow = try #require(first.window)
        try app.press(.newWindow, in: firstWindow)
        let second = try #require(app.delegate.controllers.last?.terminal)
        let secondWindow = try #require(second.window)
        app.delegate.selectWindow(secondWindow)
        try await first.waitForPromptHistory()
        try await second.waitForPromptHistory()
        let firstTop = first.visibleRowsText(0..<1)
        let secondTop = second.visibleRowsText(0..<1)

        try app.type("\u{F700}", keyCode: 126, in: first, modifiers: .command)
        #expect(first.visibleRowsText(0..<1) == firstTop)
        #expect(second.visibleRowsText(0..<1) == secondTop)

        try app.type("\u{F700}", keyCode: 126, in: second, modifiers: .command)
        #expect(second.visibleRowsText(0..<1) == ["second-prompt> command"])
    }
}

private let failedCommandHistory = shellFixture(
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

let promptHistory = shellFixture(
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

extension LocalProcessTerminalView {
    func waitForPromptHistory() async throws {
        try await expectVisibleLine("history-ready")
    }
}
