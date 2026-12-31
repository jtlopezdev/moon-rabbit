// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    func showShortenedAnswer(
        _ draft: TerminalSelectionSharing, after run: LongDraft, in split: SharingSplit
    ) async throws {
        let id = draft.excerpt.id
        let reply = "Requested 25 s (\(id):17), observed 7 s (\(id):24)."
        let pane = split.destination
        try await rerunLog(run, reply: reply + "\r\nRequest on line 17", in: split)
        try #require(run.later.split(separator: "\n").count == 120)
        try #require(pane.string.contains("HTTP 429  Retry-After: 25"))
        try captureReview(split.window, name: "burst-wide")
        split.window.setContentSize(NSSize(width: 1220, height: 448))
        split.window.contentView?.layoutSubtreeIfNeeded()
        try await eventually(split.source.rows == 24 && pane.string.contains(reply))
        try #require(!pane.string.contains("Retry-After: 25"))
        try #require(!split.source.string.contains("Retry-After: 25"))
        try #require(split.source.string.contains("Retry-After: 5"))
        try captureReview(split.window, name: "burst-compact")
    }

    @Test(arguments: [SplitDirection.right, .below])
    func delayedCitationChoosesTheSubmittedRunAndKeepsTheNextOneLocal(direction: SplitDirection)
        async throws
    {
        let split = try makeSharingSplit(direction: direction, reader: delayedAnswer)
        split.window.setContentSize(NSSize(width: 720, height: 482))
        try await split.pair()
        let draft = try split.ask()
        let reader = try #require(draft.reader)
        let submitted = try await split.submitOnlyAfterReview(draft)
        let runs = try await SharingRerun(
            reader, source: split.source, app: split.app)
        try await verifyPastedBytes(submitted, at: split.bytes)
        try await split.releaseReply(to: runs)
        try runs.showCurrentDraft(beside: split.destination)
        try await runs.followReply(in: split.destination)
        try await verifyPastedBytes(submitted, at: split.bytes)
        let human = SharingSplit.command + "xx\r" + SharingRerun.command + SharingRerun.partial
        try #require(try Data(contentsOf: split.input) == Data(human.utf8))
        try await runs.finishCommand(in: split.source)
        #expect(try Data(contentsOf: split.input) == Data((human + "xx\r").utf8))
        #expect(
            split.clipboardUnchanged
                && split.fixture.activity.runtime.events.isEmpty)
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
}

extension SharingSplit {
    func rejectBareNumber() throws {
        let pane = destination
        try #require(window.makeFirstResponder(pane))
        let bare = "line 17"
        pane.selectOccurrence(bare)
        try #require(pane.accessibilitySelectedText() == bare)
        try #require(window.titlebar.ask?.title == "Ask")
        try #require(app.delegate.readers.resolve(bare) == nil)
        try #require(window.makeFirstResponder(source))
    }

    func checkDelay(_ line: String, reader: TerminalReading) async throws {
        let pane = destination
        await drainTerminalCallbacks()
        let value = line == "17" ? "HTTP 429  Retry-After: 25" : "retry after 7 seconds"
        try #require(window.firstResponder === reader.textView)
        try #require(reader.textView.accessibilitySelectedText() == value)
        try captureReview(window, name: "burst-\(line)")
        _ = try visibleText(value, in: reader.textView)
        _ = try visibleText("Requested 25 s", in: pane)
        _ = try visibleText("observed 7 s", in: pane)
    }

    fileprivate func submitOnlyAfterReview(_ draft: TerminalSelectionSharing) async throws -> Data {
        let preview = try draft.promptView()
        let prompt = draft.prompt
        try #require(preview.string.utf8.elementsEqual(prompt.utf8))
        let paste = Data("\u{1b}[200~\(prompt)\u{1b}[201~".utf8)
        try checkUndisclosed()
        let submit = try review()
        try checkUndisclosed()
        try #require(try Data(contentsOf: input) == Data(SharingSplit.command.utf8))
        try perform(.click(submit), .click(submit), .expect(.writes(1)))
        try await verifyPastedBytes(paste, at: bytes)
        try #require(!destination.string.contains("submitted"))
        try #require(clipboardUnchanged)
        try app.type(.enter, in: destination)
        try await expectOutput("submitted", in: destination.string)
        return paste + Data([13])
    }

    fileprivate func releaseReply(to runs: SharingRerun) async throws {
        let editor = try #require(runs.later.sharing?.question.currentEditor())
        try #require(window.firstResponder === editor)
        let id = runs.queued.excerpt.id
        let reply = "Cache miss \(id):1\r\nRetry (\(id):2).\r\nCan you share the timeout line?\r\n"
        try Data(reply.utf8).write(to: home.appending(path: "reply"), options: .atomic)
        try await expectOutput("timeout line", in: destination.string)
        await drainTerminalCallbacks()
        #expect(window.firstResponder === editor)
        #expect(window.sharingSidebar?.current === runs.later)
        #expect(recipientWrites == 2)
        try runs.verifyReadings()
    }
}
