// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

/// Both sides record input in an isolated directory. Only zsh interprets a
/// command. The second job records even a stray Return after the paste.
@MainActor
final class SharingSplit {
    let fixture: SelectionFixture
    let controller: TerminalWindowController
    let window: TerminalWindow
    let human: PrismSession
    let recipient: PrismSession
    let home: URL
    let changes: Int
    private(set) var expectedInput = Data()
    static let selected = "cache miss\nretry later"
    static let command = "echo private-"
    var app: AppFixture { fixture.app }
    var source: PrismTerminalView { human.terminal }
    var destination: PrismTerminalView { recipient.terminal }
    var clipboardUnchanged: Bool { fixture.board.changeCount == changes }
    var recipientWrites: Int { recipient.process.sendCount }
    var panel: TerminalDraftPanel? { window.sharingSidebar?.panel }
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

    nonisolated static let sampleShell = #"""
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

    static func shell(in home: URL, script: String = sampleShell) throws -> ShellLaunchPlan {
        try script.write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        return ShellLaunchPlan(
            executable: "/bin/zsh", arguments: ["-di"], argumentZero: "zsh",
            directory: home.path, environment: ["HOME": home.path, "ZDOTDIR": home.path])
    }

    func begin(paired: Bool = false, ready: String = "input-ready") async throws {
        if paired {
            try await eventually(self.destination.string.contains(ready))
            try fixture.chooseRecipient()
            try #require(controller.draftPairing?.recipient?.pane?.session === recipient)
        }
        let terminal = human.terminal
        try await waitFor("the interactive shell and the foreground reader") {
            terminal.string.contains("private-before\n\(Self.selected)\nprivate-after")
                && terminal.string.contains("live> ")
                && recipient.terminal.string.contains(ready)
        }
        try #require(human.process.shellPid != recipient.process.shellPid)
        if ready == "input-ready" { try checkUndisclosed() }
        try fixture.app.press(.focusOtherPane, in: window)
        try #require(controller.focusedCommandSession === human)
        try #require(human.send(Array(Self.command.utf8)))
        try await eventually(terminal.string.contains(Self.command))
        terminal.selectOccurrence(Self.selected)
        try #require(try Data(contentsOf: input) == Data(Self.command.utf8))
    }

    func ask() throws -> TerminalSelectionSharing {
        let button = try #require(window.titlebar.ask)
        try #require(button.accessibilityPerformPress())
        let reader = try #require(fixture.app.delegate.readers.drafts.last)
        let sharing = try #require(reader.sharing)
        let editor = try sharing.editQuestion("Why?")
        try reader.click("Exact prompt")
        try #require(sharing.excerpt.text == Self.selected)
        try #require(!sharing.disclosure.scroll.isHidden)
        try escape(editor, to: human.view)
        return sharing
    }

    func complete() async throws {
        try fixture.app.type(.x, .x, .enter, in: human.terminal)
        try Data().write(to: home.appending(path: "advance"))
        try await waitFor("new output from both panes") {
            self.human.terminal.string.contains("\nprivate-xx")
                && self.recipient.terminal.string.contains("new agent output")
        }
        try #require(try Data(contentsOf: input) == Data((Self.command + "xx\r").utf8))
    }

    /// Keep one cumulative transcript. A checkpoint with no new bytes catches
    /// late writes. A reviewed paste also needs the writer's completion counts.
    func expectInput(_ addition: String = "", writes: Int? = nil) async throws {
        expectedInput.append(contentsOf: addition.utf8)
        if let writes {
            try await verifyReviewedPaste(expectedInput, writes: writes)
        } else {
            try await verifyPastedBytes(expectedInput, at: bytes)
        }
    }

    func sendReturn() throws {
        try app.type(.enter, in: destination)
        expectedInput.append(13)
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

extension TerminalWindowTests {
    func makeSharingSplit(
        direction: SplitDirection = .right,
        shell: String = SharingSplit.sampleShell,
        reader: DraftReader = .raw, expectedQueuedKeys: Int = 0,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> SharingSplit {
        let home = try temporaryHome()
        let plan = try SharingSplit.shell(in: home, script: shell)
        let source = SelectionFixture(plan: plan, expectedQueuedKeys: expectedQueuedKeys).scoped(
            sourceLocation: sourceLocation)
        let job = reader.launch(in: home)
        return try SharingSplit(
            source, home: home, direction: direction,
            job: sharedForegroundReader(job, replacing: reader == .replacement))
    }
}

/// Expected wire framing, independent of the production paste encoder.
func bracketed(_ prompt: String) -> String { "\u{1b}[200~\(prompt)\u{1b}[201~" }

enum DraftReader {
    case raw, replacement, gated, bulk, delayed, demo

    func launch(in home: URL) -> ShellLaunchPlan {
        let script = #"""
            /bin/stty raw -echo || exit 1
            exec 3>bytes
            \#(program)
            """#
        return ShellLaunchPlan(
            executable: "/bin/zsh", arguments: ["-f", "-c", script], argumentZero: "zsh",
            directory: home.path)
    }

    private var program: String {
        let ready = #"printf '\033[?2004hinput-ready\r\n'"#
        let record = #"while IFS= read -r -k 1 byte; do printf '%s' "$byte" >&3; done"#
        switch self {
        case .raw, .replacement: return ready + "\n" + record
        case .gated, .bulk:
            return #"""
                \#(ready)
                while [ ! -f advance ]; do /bin/sleep 0.02; done
                printf 'new agent output\r\n'
                \#(self == .bulk ? "exec /bin/cat >&3" : record)
                """#
        case .delayed:
            return #"""
                \#(ready)
                while IFS= read -r -k 1 byte; do
                    printf '%s' "$byte" >&3
                    if [[ $byte == $'\r' ]]; then
                        printf 'submitted\r\n'
                        while [[ ! -f reply ]]; do /bin/sleep 0.02; done
                        /bin/cat reply
                    fi
                done
                """#
        case .demo:
            return #"""
                printf '\033[?2004h\033[35;1mAgent session\033[0m\r\n'
                printf 'Ready for a question\r\n\r\n› '
                \#(record)
                """#
        }
    }
}
