// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func challengeOneKeptAssertionWithoutSharingThePassingRerun(copy: Bool) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        split.window.setFrame(NSRect(x: 90, y: 90, width: 720, height: 482), display: true)
        try await split.pair()
        let original = try openQuestion("Check R17", in: split)
        var bytes = Data()
        try await submitUpload(original, in: split, bytes: &bytes)
        let failure = "R17 FAIL cache.expiry expected=60 actual=30"
        let kept = try await keepAssertion(failure, in: split)
        defer { kept.close() }
        let pending = try prepareRerun(in: split)
        if copy {
            try await quote(kept, line: failure, in: split, bytes: &bytes)
        } else {
            let narrowed = try split.askFromKeep(kept, shortcut: true)
            try await checkNewQuestion(narrowed, line: failure, in: split, bytes: bytes)
            try await submitUpload(narrowed, in: split, bytes: &bytes)
            try checkReceipts(original, narrowed: narrowed, in: split)
        }
        try await verifyChallenge(kept, line: failure, pending: pending, in: split, bytes: bytes)
    }

    private func verifyChallenge(
        _ kept: TerminalReadingWindow, line: String, pending: TerminalSelectionSharing,
        in split: SharingSplit, bytes: Data
    ) async throws {
        try await verifyPastedBytes(bytes, at: split.bytes)
        #expect(kept.reading.searchField.stringValue == line)
        #expect(try Data(contentsOf: split.input) == Data((SharingSplit.command + "z").utf8))
        #expect(pending.lastQueued == nil && pending.question.stringValue == "Did it recover?")
    }

    private func quote(
        _ kept: TerminalReadingWindow, line: String, in split: SharingSplit, bytes: inout Data
    ) async throws {
        let text = kept.reading.textView
        let receiver = split.recipient.terminal
        let board = split.fixture.board
        try #require(kept.firstResponder === text && receiver.clipboard === board)
        text.copy(nil)
        try #require(board.string(forType: .string) == line)
        try #require(split.recipient.process.sendCount == 2)
        split.keyForCommands(split.window)
        try #require(split.window.makeFirstResponder(receiver))
        receiver.paste(nil)
        bytes.append(contentsOf: "\u{1b}[200~\(line)\u{1b}[201~".utf8)
        try await verifyReviewedPaste(bytes, in: split, writes: 3)
        let readers = split.fixture.app.delegate.readers
        try #require(readers.drafts.count == 2 && readers.windows == [kept])
        let human = split.human.terminal
        try #require(split.window.makeFirstResponder(human))
        try split.fixture.app.type("z", keyCode: UInt16(kVK_ANSI_Z), in: human)
        try await verifyPastedBytes(Data((SharingSplit.command + "z").utf8), at: split.input)
    }

    private func openQuestion(_ question: String, in split: SharingSplit) throws
        -> TerminalSelectionSharing
    {
        let reader = try split.fixture.open("Ask About Selection…")
        let draft = try #require(reader.sharing)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText(question, replacementRange: editor.selectedRange())
        return draft
    }

    private func keepAssertion(_ line: String, in split: SharingSplit) async throws
        -> TerminalReadingWindow
    {
        let session = split.recipient
        let output = "\r\nprivate_agent_A\r\n\(line)\r\nprivate_agent_B\r\n"
        session.dataReceived(slice: Array(output.utf8)[...])
        try await waitFor("agent's synthetic report") {
            session.terminal.string.contains("private_agent_B")
        }
        try #require(split.window.firstResponder === session.terminal)
        try #require(
            session.terminal.columns < line.count && !session.terminal.string.contains(line))
        let kept = try split.keepOutput()
        try #require(kept.reading.textView.string.contains("private_agent_A"))
        _ = try kept.choosePassage(line)
        try captureReview(kept, name: "kept-search")
        return kept
    }

    private func prepareRerun(in split: SharingSplit) throws -> TerminalSelectionSharing {
        split.keyForCommands(split.window)
        try #require(split.window.makeFirstResponder(split.human.terminal))
        let rerun = "R18 PASS"
        split.human.dataReceived(slice: Array(("\r\n" + rerun).utf8)[...])
        split.human.render()
        let view = split.human.terminal
        let selected = (view.string as NSString).range(of: rerun)
        try #require(selected.location != NSNotFound)
        view.setSelectedRange(selected)
        let pending = try openQuestion("Did it recover?", in: split)
        try #require(split.window.makeFirstResponder(view))
        let kept = try #require(split.fixture.app.delegate.readers.windows.last)
        split.keyForCommands(kept)
        return pending
    }

    private func checkNewQuestion(
        _ draft: TerminalSelectionSharing, line: String, in split: SharingSplit, bytes: Data
    ) async throws {
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText("Does this prove a bug?", replacementRange: editor.selectedRange())
        try #require(draft.excerpt.text == line && draft.excerpt.lineCount == 1)
        #expect(!draft.prompt.contains("R18") && !draft.prompt.contains("private"))
        #expect(draft.choices.title == "Draft 3 of 3")
        split.window.setCustomTabTitle("Release checks")
        try captureReview(split.window, name: "kept-question")
        #expect(draft.excerpt.resolve(draft.excerpt.id + ":1") != nil)
        try #require(split.recipient.process.sendCount == 2)
        try #require(try Data(contentsOf: split.bytes) == bytes)
        try split.fixture.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: editor)
        try #require(split.window.firstResponder === split.human.terminal)
        try split.fixture.app.type("z", keyCode: UInt16(kVK_ANSI_Z), in: split.human.terminal)
        try await verifyPastedBytes(Data((SharingSplit.command + "z").utf8), at: split.input)
        try #require(try Data(contentsOf: split.bytes) == bytes)
        #expect(split.window.frame.size == CGSize(width: 720, height: 482))
    }

    private func checkReceipts(
        _ first: TerminalSelectionSharing,
        narrowed: TerminalSelectionSharing, in split: SharingSplit
    ) throws {
        try split.control("Last paste").performClick(nil)
        try verifyVisiblePrompt(narrowed)
        try split.control("Done").performClick(nil)
        try split.control("Show Draft").performClick(nil)
        let choices = narrowed.choices
        choices.selectItem(at: 0)
        try #require(choices.sendAction(choices.action, to: choices.target))
        try #require(first.reader?.sidebar?.current?.sharing === first)
        try split.control("Show Terminal").performClick(nil)
        try split.control("Last paste").performClick(nil)
        try verifyVisiblePrompt(first)
        #expect(first.excerpt.id != narrowed.excerpt.id)
        #expect(first.lastQueued?.prompt == first.prompt)
        #expect(narrowed.lastQueued?.prompt == narrowed.prompt)
        #expect(split.recipient.process.sendCount == 4)
        #expect(split.fixture.board.changeCount == split.changes)
    }
}
