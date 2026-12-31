// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func challengeOneKeptAssertionWithoutSharingThePassingRerun(copy: Bool) async throws {
        let split = try makeSharingSplit()
        split.window.setFrame(NSRect(x: 90, y: 90, width: 720, height: 482), display: true)
        try await split.pair()
        let original = try split.openQuestion("Check R17")
        var bytes = Data()
        try await split.submitUpload(original, bytes: &bytes)
        let failure = "R17 FAIL cache.expiry expected=60 actual=30"
        let kept = try await split.keepAssertion(failure)
        defer { kept.close() }
        let pending = try split.prepareRerun()
        if copy {
            try await split.quote(kept, line: failure, bytes: &bytes)
        } else {
            let narrowed = try split.askFromKeep(kept, shortcut: true)
            try await split.checkNewQuestion(narrowed, line: failure, bytes: bytes)
            try await split.submitUpload(narrowed, bytes: &bytes)
            try split.checkReceipts(original, narrowed: narrowed)
        }
        try await split.verifyChallenge(kept, line: failure, pending: pending, bytes: bytes)
    }
}

extension SharingSplit {
    fileprivate func verifyChallenge(
        _ kept: TerminalReadingWindow, line: String, pending: TerminalSelectionSharing, bytes: Data
    ) async throws {
        try await verifyPastedBytes(bytes, at: self.bytes)
        #expect(kept.reading.searchField.stringValue == line)
        #expect(try Data(contentsOf: input) == Data((SharingSplit.command + "z").utf8))
        #expect(pending.lastQueued == nil && pending.question.stringValue == "Did it recover?")
    }

    fileprivate func quote(_ kept: TerminalReadingWindow, line: String, bytes: inout Data)
        async throws
    {
        let text = kept.reading.textView
        let receiver = destination
        let board = fixture.board
        try #require(kept.firstResponder === text && receiver.clipboard === board)
        text.copy(nil)
        try #require(board.string(forType: .string) == line)
        try #require(recipientWrites == 2)
        keyForCommands(window)
        try #require(window.makeFirstResponder(receiver))
        receiver.paste(nil)
        bytes.append(contentsOf: "\u{1b}[200~\(line)\u{1b}[201~".utf8)
        try await verifyReviewedPaste(bytes, writes: 3)
        let readers = app.delegate.readers
        try #require(readers.drafts.count == 2 && readers.windows == [kept])
        let human = source
        try #require(window.makeFirstResponder(human))
        try app.type(.z, in: human)
        try await verifyPastedBytes(Data((SharingSplit.command + "z").utf8), at: input)
    }

    fileprivate func openQuestion(_ question: String) throws -> TerminalSelectionSharing {
        let (_, draft) = try fixture.openQuestion()
        try draft.editQuestion(question)
        return draft
    }

    fileprivate func keepAssertion(_ line: String) async throws -> TerminalReadingWindow {
        let session = recipient
        let output = "\r\nprivate_agent_A\r\n\(line)\r\nprivate_agent_B\r\n"
        session.receiveFrames(output)
        try await expectOutput("private_agent_B", in: session.terminal.string)
        try #require(window.firstResponder === session.terminal)
        try #require(
            session.terminal.columns < line.count && !session.terminal.string.contains(line))
        let kept = try keepOutput()
        try #require(kept.reading.textView.string.contains("private_agent_A"))
        _ = try kept.choosePassage(line)
        try captureReview(kept, name: "kept-search")
        return kept
    }

    fileprivate func prepareRerun() throws -> TerminalSelectionSharing {
        keyForCommands(window)
        try #require(window.makeFirstResponder(source))
        let rerun = "R18 PASS"
        human.receiveFrames(("\r\n" + rerun))
        human.render()
        let view = source
        let selected = (view.string as NSString).range(of: rerun)
        try #require(selected.location != NSNotFound)
        view.setSelectedRange(selected)
        let pending = try openQuestion("Did it recover?")
        try #require(window.makeFirstResponder(view))
        let kept = try #require(app.delegate.readers.windows.last)
        keyForCommands(kept)
        return pending
    }

    fileprivate func checkNewQuestion(_ draft: TerminalSelectionSharing, line: String, bytes: Data)
        async throws
    {
        let editor = try draft.editQuestion()
        let question = "Does this prove a bug?"
        editor.insertText(question, replacementRange: editor.selectedRange())
        try draft.requireKeptPrompt(line: line, question: question)
        #expect(draft.choices.title == "Draft 3 of 3")
        window.setCustomTabTitle("Release checks")
        try captureReview(window, name: "kept-question")
        #expect(draft.excerpt.resolve(draft.excerpt.id + ":1") != nil)
        try #require(recipientWrites == 2)
        try #require(try Data(contentsOf: self.bytes) == bytes)
        try perform(
            .type(.escape, in: editor), .expect(.focused(source)), .type(.z, in: source)
        )
        try await verifyPastedBytes(Data((SharingSplit.command + "z").utf8), at: input)
        try #require(try Data(contentsOf: self.bytes) == bytes)
        #expect(window.frame.size == CGSize(width: 720, height: 482))
    }

    fileprivate func checkReceipts(
        _ first: TerminalSelectionSharing, narrowed: TerminalSelectionSharing
    ) throws {
        try perform(.control("Last paste"))
        try narrowed.verifyVisiblePrompt()
        try perform(.control("Done"), .control("Show Draft"))
        let choices = narrowed.choices
        choices.selectItem(at: 0)
        try #require(choices.sendAction(choices.action, to: choices.target))
        try #require(first.reader?.sidebar?.current?.sharing === first)
        try perform(.control("Show Terminal"), .control("Last paste"))
        try first.verifyVisiblePrompt()
        #expect(first.excerpt.id != narrowed.excerpt.id)
        #expect(first.lastQueued?.prompt == first.prompt)
        #expect(narrowed.lastQueued?.prompt == narrowed.prompt)
        #expect(recipientWrites == 4)
        #expect(clipboardUnchanged)
    }
}
