// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

/// Both sides record input in an isolated directory. Only zsh interprets a
/// command. The second job records even a stray Return after the paste.
@MainActor
struct SharingSplit {
    let fixture: SelectionFixture
    let controller: TerminalWindowController
    let window: TerminalWindow
    let human: PrismSession
    let recipient: PrismSession
    let home: URL
    let changes: Int
    static let selected = "cache miss\nretry later"
    static let command = "echo private-"
    var input: URL { home.appending(path: "human") }
    var bytes: URL { home.appending(path: "bytes") }

    init(_ fixture: SelectionFixture, home: URL, direction: SplitDirection, job: ShellLaunchPlan)
        throws
    {
        self.fixture = fixture
        self.home = home
        changes = fixture.board.changeCount
        controller = try #require(fixture.app.delegate.controllers.first)
        window = try #require(controller.terminalWindow)
        human = try #require(controller.activePane.session as? PrismSession)
        controller.split(direction, plan: job) { frame in
            startupSession(frame, copyActivity: fixture.activity)
        }
        recipient = try #require(controller.focusedCommandSession as? PrismSession)
        try #require(recipient !== human)
        try #require(recipient.terminal.clipboard === fixture.board)
    }

    static func shell(in home: URL) throws -> ShellLaunchPlan {
        let script = #"""
            exec 3>human
            bindkey -e
            record-key() { print -rn -u3 -- "$KEYS"; zle .self-insert }
            record-line() { print -rn -u3 -- "$KEYS"; zle .accept-line }
            zle -N self-insert record-key
            zle -N accept-line record-line
            print private-before
            print 'cache miss'
            print 'retry later'
            print private-after
            PROMPT='live> '
            """#
        try script.write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        return ShellLaunchPlan(
            executable: "/bin/zsh", arguments: ["-di"], argumentZero: "zsh",
            directory: home.path, environment: ["HOME": home.path, "ZDOTDIR": home.path])
    }

    static func reader(in home: URL, bulk: Bool = false) -> ShellLaunchPlan {
        let consume =
            bulk
            ? "exec /bin/cat >&3"
            : #"while IFS= read -r -k 1 byte; do printf '%s' "$byte" >&3; done"#
        let script = #"""
            /bin/stty raw -echo || exit 1
            exec 3>bytes
            printf '\033[?2004hinput-ready\r\n'
            while [ ! -f advance ]; do /bin/sleep 0.02; done
            printf 'new agent output\r\n'
            \#(consume)
            """#
        return ShellLaunchPlan(
            executable: "/bin/zsh", arguments: ["-f", "-c", script], argumentZero: "zsh",
            directory: home.path)
    }

    func begin(ready: String = "input-ready") async throws {
        let terminal = human.terminal
        try await waitFor("the interactive shell and the foreground reader") {
            terminal.string.contains("private-before\n\(Self.selected)\nprivate-after")
                && terminal.string.contains("live> ")
                && recipient.terminal.string.contains(ready)
        }
        try #require(human.process.shellPid != recipient.process.shellPid)
        if ready == "input-ready" { try checkUndisclosed() }
        try fixture.app.pressFocusPaneShortcut(in: window)
        try #require(controller.focusedCommandSession === human)
        try #require(human.send(Array(Self.command.utf8)))
        try await waitFor("the partial command in the line editor") {
            terminal.string.contains(Self.command)
        }
        terminal.setSelectedRange((terminal.string as NSString).range(of: Self.selected))
        try #require(try Data(contentsOf: input) == Data(Self.command.utf8))
    }

    func ask() throws -> TerminalSelectionSharing {
        let button = try #require(window.titlebar.ask)
        try #require(button.accessibilityPerformPress())
        let reader = try #require(fixture.app.delegate.readers.drafts.last)
        let sharing = try #require(reader.sharing)
        let editor = try #require(sharing.question.currentEditor() as? NSTextView)
        editor.insertText("Why?", replacementRange: editor.selectedRange())
        let panel = reader.view
        let preview = try #require(alertButton("Exact prompt", in: panel))
        preview.performClick(nil)
        try #require(sharing.excerpt.text == Self.selected)
        try #require(!sharing.disclosure.scroll.isHidden)
        try fixture.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: editor)
        try #require(window.firstResponder === human.view)
        return sharing
    }

    func complete() async throws {
        for _ in 0..<2 {
            try fixture.app.type("x", keyCode: UInt16(kVK_ANSI_X), in: human.terminal)
        }
        try fixture.app.type("\r", keyCode: UInt16(kVK_Return), in: human.terminal)
        try Data().write(to: home.appending(path: "advance"))
        try await waitFor("new output from both panes") {
            self.human.terminal.string.contains("\nprivate-xx")
                && self.recipient.terminal.string.contains("new agent output")
        }
        try #require(try Data(contentsOf: input) == Data((Self.command + "xx\r").utf8))
    }

    func checkUndisclosed(sourceLocation: SourceLocation = #_sourceLocation) throws {
        try fixture.keyboard.check(sourceLocation: sourceLocation)
        let recorded = try Data(contentsOf: bytes)
        let sends = recipient.process.sendCount
        let total = recipient.process.total
        try #require(
            sends == 0,
            "Before insertion, \(sends) writes, \(total) completed bytes, \(recorded.count) recorded",
            sourceLocation: sourceLocation)
        try #require(total == 0, sourceLocation: sourceLocation)
        try #require(recorded.isEmpty, sourceLocation: sourceLocation)
        try #require(fixture.board.changeCount == changes, sourceLocation: sourceLocation)
    }
}
