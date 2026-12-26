// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below])
    func delayedCitationChoosesTheSubmittedRunAndKeepsTheNextOneLocal(direction: SplitDirection)
        async throws
    {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let split = try SharingSplit(
            fixture, home: home, direction: direction,
            job: sharedForegroundReader(delayedAnswer(in: home)))
        split.window.setContentSize(NSSize(width: 720, height: 482))
        try await split.pair()
        let draft = try split.ask()
        let reader = try #require(draft.reader)
        let submitted = try await submitOnlyAfterReview(draft, in: split)
        let runs = try await SharingRerun(reader, source: split.human.terminal, app: fixture.app)
        try await verifyPastedBytes(submitted, at: split.bytes)
        try await releaseReply(to: runs, in: split)
        try runs.showCurrentDraft(beside: split.recipient.terminal)
        try await runs.followReply(in: split.recipient.terminal)
        try await verifyPastedBytes(submitted, at: split.bytes)
        let human = SharingSplit.command + "xx\r" + SharingRerun.command + SharingRerun.partial
        try #require(try Data(contentsOf: split.input) == Data(human.utf8))
        try await runs.finishCommand(in: split.human.terminal)
        #expect(try Data(contentsOf: split.input) == Data((human + "xx\r").utf8))
        #expect(
            fixture.board.changeCount == split.changes && fixture.activity.runtime.events.isEmpty)
    }

    func delayedAnswer(in home: URL) -> ShellLaunchPlan {
        let script = #"""
            /bin/stty raw -echo || exit 1
            exec 3>bytes
            printf '\033[?2004hinput-ready\r\n'
            while IFS= read -r -k 1 byte; do
                printf '%s' "$byte" >&3
                if [[ $byte == $'\r' ]]; then
                    printf 'submitted\r\n'
                    while [[ ! -f reply ]]; do /bin/sleep 0.02; done
                    /bin/cat reply
                fi
            done
            """#
        return ShellLaunchPlan(
            executable: "/bin/zsh", arguments: ["-f", "-c", script], argumentZero: "zsh",
            directory: home.path)
    }

    private func submitOnlyAfterReview(_ draft: TerminalSelectionSharing, in split: SharingSplit)
        async throws -> Data
    {
        let preview = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        let prompt = draft.prompt
        try #require(preview.string.utf8.elementsEqual(prompt.utf8))
        let paste = Data("\u{1b}[200~\(prompt)\u{1b}[201~".utf8)
        try split.checkUndisclosed()
        let submit = try split.review()
        try split.checkUndisclosed()
        try #require(try Data(contentsOf: split.input) == Data(SharingSplit.command.utf8))
        submit.performClick(nil)
        submit.performClick(nil)
        try #require(split.recipient.process.sendCount == 1)
        try await verifyPastedBytes(paste, at: split.bytes)
        try #require(!split.recipient.terminal.string.contains("submitted"))
        try #require(split.fixture.board.changeCount == split.changes)
        try split.fixture.app.type("\r", keyCode: 36, in: split.recipient.terminal)
        try await waitFor("an independent Return") {
            split.recipient.terminal.string.contains("submitted")
        }
        return paste + Data([13])
    }

    private func releaseReply(to runs: SharingRerun, in split: SharingSplit) async throws {
        let editor = try #require(runs.later.sharing?.question.currentEditor())
        try #require(split.window.firstResponder === editor)
        let id = runs.queued.excerpt.id
        let reply = "Cache miss \(id):1\r\nRetry (\(id):2).\r\nCan you share the timeout line?\r\n"
        try Data(reply.utf8).write(to: split.home.appending(path: "reply"), options: .atomic)
        try await waitFor("the late response") {
            split.recipient.terminal.string.contains("timeout line")
        }
        await drainTerminalCallbacks()
        #expect(split.window.firstResponder === editor)
        #expect(split.window.sharingSidebar?.current === runs.later)
        #expect(split.recipient.process.sendCount == 2)
        try runs.verifyReadings()
    }
}
