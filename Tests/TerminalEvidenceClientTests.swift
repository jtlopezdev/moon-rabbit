// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func identicalSubmissionsCanNameDistinctFilesWithoutACommandOrAnExit() async throws {
        let client = FileEvidenceClient()
        let bytes = Data("same approved question".utf8)
        let first = try await client.prepare(bytes)
        client.entries.append(.init(approved: bytes, answer: "OK", files: ["a.txt"]))
        let a = try await first()
        client.entries.append(.init(approved: Data(), answer: "unrelated", files: ["private"]))
        let second = try await client.prepare(bytes)
        client.entries.append(.init(approved: bytes, answer: "OK", files: ["b.txt"]))
        let b = try await second()
        #expect(client.reads.isEmpty)
        for (record, name) in [(b, "b.txt"), (a, "a.txt"), (b, "b.txt")] {
            let result = try await record.read()
            let file = try #require(result.sources.first)
            #expect(file.label == name && file.command == nil)
            #expect(file.output == "policy\nlimit = 25\n")
        }
        #expect(client.reads == [2, 0, 2])
    }
}

extension TerminalWindowTests {
    @Test
    func leavingReviewBeforePreparationSkipsTheClient() async throws {
        try await withFileEvidence { pair in
            try pair.press("Review Draft")
            let pending = try #require(pair.panel?.preflight)
            try #require(pair.split.window.makeFirstResponder(pair.split.human.terminal))
            try #require(pending.isCancelled)
            await pending.value
            #expect(pair.client.preparations.isEmpty)
            #expect(pair.panel?.insertButton == nil && pair.panel?.approval == nil)
            #expect(pair.draft.lastQueued == nil)
            try pair.split.checkUndisclosed()
            try await pair.submit(["a.txt"], answer: "Run 1 `limit = 25`")
            #expect(pair.client.preparations.count == 1 && pair.client.observed == [0])
        }
    }

    @Test
    func anInputCitationWithoutAQuoteStillOffersShowLine() async throws {
        try await withFileEvidence { pair in
            let token = "[\(pair.draft.excerpt.id):1]"
            let answer = "The cache missed. \(token)"
            try await pair.submit([], answer: answer)
            try await pair.verifyNoQuotedResult()
            let split = pair.split
            try await split.recipient.presentUpdate("\r\n\(answer)\r\n")
            let view = split.recipient.terminal
            try #require(view.string.contains(token))
            view.setSelectedRange((view.string as NSString).range(of: token))
            try split.fixture.app.pressSelectionButton("Show line 1", in: split.window)
            let reader = try #require(pair.draft.reader)
            #expect(reader.textView.accessibilitySelectedText() == "cache miss")
            #expect(reader.status.stringValue == "Line 1" && pair.client.reads == [0])
            try await pair.verifyInput()
        }
    }

    @Test
    func reviewedFilesOpenSecondFirstSecondAndRestoreTheUnfinishedCommand() async throws {
        try await withFileEvidence { pair in
            try await pair.submit(["a.txt"], answer: "Run 1 `limit = 25`")
            try await pair.ordinary()
            try await pair.submit(["b.txt"], answer: "Run 2 `limit = 25`")
            let recap = "Run 2 `limit = 25`\nRun 1 `limit = 25`"
            try await pair.submit([], answer: recap)
            try #require(pair.client.observed == [0, 2, 3] && pair.client.reads.isEmpty)
            try #require(pair.split.window.makeFirstResponder(pair.split.human.terminal))
            try await pair.checkRecap()
            try await pair.verifyReturnToShell()
        }
    }
}

extension FileEvidencePair {
    private func moveThroughSource(to title: String) throws {
        let app = split.fixture.app
        let view = try #require(panel?.visit?.selectedView)
        let picker = try #require(panel?.visit?.sourcePicker)
        let button = try split.control(title)
        let tab = UInt16(kVK_Tab)
        try app.type("\t", keyCode: tab, in: view)
        try #require(
            split.window.firstResponder === picker && picker.accessibilityLabel() == "Source")
        try app.type("\t", keyCode: tab, in: picker)
        try #require(split.window.firstResponder === button)
        try app.type("\t", keyCode: tab, in: button, modifiers: .shift)
        try #require(split.window.firstResponder === picker)
    }

    func checkRecap() async throws {
        try await inspect("Check", "Run 2", file: "b.txt")
        try #require(client.reads == [3, 2])
        try moveThroughSource(to: "Next")
        try await inspect("Next", "Run 1", file: "a.txt")
        try #require(client.reads == [3, 2, 0])
        try #require(panel?.visit?.hasNext == false)
        try moveThroughSource(to: "Done")
        let picker = try #require(panel?.visit?.sourcePicker)
        try split.fixture.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: picker)
        try #require(split.window.firstResponder === split.human.terminal)
        try press("Last paste")
        let preview = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        try #require(preview.string.utf8.elementsEqual(client.preparations.last ?? Data()))
        draft.reader?.textView.cancelOperation(nil)
        try #require(split.window.firstResponder === split.human.terminal)
        try await inspect("Check", "Run 2", file: "b.txt")
        try #require(client.reads == [3, 2, 0, 3, 2])
    }
}

extension TerminalWindowTests {
    @Test
    func ambiguousFilesRequireANamedChoiceAndRejectChangesOnReopen() async throws {
        try await withFileEvidence { pair in
            try await pair.submit(["a.txt", "b.txt"], answer: "Run 1 `limit = 25`")
            try pair.press("Check")
            try await pair.chooseSecondFile()
            try pair.press("Done")
            let entry = pair.client.entries[0]
            pair.client.entries[0].text = "policy\nlimit = 5\n"
            try await pair.refuse(.mismatch)
            pair.client.entries[0] = entry
            pair.client.entries[0].files = ["c.txt", "b.txt"]
            try await pair.refuse(.mismatch)
            let original = try #require(pair.panel?.checkedPaste?.frozen)
            #expect(original.sources.map(\.label) == ["a.txt", "b.txt"])
        }
    }

    @Test
    func incompleteAndEditedEntriesNeverReachTheFileReader() async throws {
        try await withFileEvidence { pair in
            try await pair.submit(["a.txt"], answer: "Run 1 `limit = 25`")
            let record = pair.client.entries[0]
            pair.client.entries[0].files = ["a.txt", "a.txt"]
            try await pair.refuse(.mismatch)
            pair.client.entries[0] = record
            pair.client.entries[0].complete = false
            try await pair.refuse(.unfinished)
            pair.client.entries[0] = .init(
                approved: Data("edited".utf8), answer: record.answer, files: record.files)
            try await pair.refuse(.mismatch)
            try #require(pair.panel?.checkedPaste?.frozen == nil)
            pair.client.entries[0] = record
            try await pair.inspect("Check", "Run 1", file: "a.txt")
            try pair.press("Done")
        }
    }

    @Test
    func anAmbiguousSubmissionCannotOpenEitherFileOrHideThePreviousRun() async throws {
        try await withFileEvidence { pair in
            try await pair.submit(["a.txt"], answer: "Run 1 `limit = 25`")
            let bytes = try await pair.paste()
            let possible = FileEvidenceClient.Entry(
                approved: bytes, answer: "Run 2 `limit = 25`", files: ["b.txt"])
            pair.client.entries += [possible, possible]
            try await pair.sendReturn()
            try await waitFor("the earlier run label") {
                pair.panel?.checkedPaste?.button?.title == "Check Run 1"
            }
            try #require(pair.client.observed == [0] && pair.client.reads.isEmpty)
            try #require(pair.draft.lastQueued?.run == 2)
            try await pair.inspect("Check Run 1", "Run 1", file: "a.txt")
            try #require(pair.client.reads == [0])
            try pair.press("Done")
        }
    }

    @Test(arguments: [false, true])
    func disconnectRevokesQueuedAndOutstandingFileReads(afterRequest: Bool) async throws {
        try await withFileEvidence { pair in
            try await pair.submit(["a.txt"], answer: "Run 1 `limit = 25`")
            try #require(pair.split.window.makeFirstResponder(pair.split.human.terminal))
            try await pair.disconnectDuringCheck(afterRequest: afterRequest)
            try #require(pair.split.window.firstResponder === pair.split.human.terminal)
            try await pair.verifyInput()
        }
    }
}

extension FileEvidencePair {
    func chooseSecondFile() async throws {
        try await waitFor("an explicit choice") { self.panel?.visit?.choices.count == 2 }
        let visit = try #require(panel?.visit)
        try #require(visit.displayed == nil && visit.selectedView == nil)
        let menu = try #require(visit.sourcePicker?.menu)
        let choices = menu.items.filter { $0.title.hasSuffix("Line 2") }
        try #require(choices.map(\.title) == ["Run 1 · a.txt · Line 2", "Run 1 · b.txt · Line 2"])
        menu.performActionForItem(at: menu.index(of: choices[1]))
        try #require(visit.displayed?.source?.id == .init("b.txt"))
        try #require(visit.selectedView?.selectedRange() == visit.displayed?.row?.range)
        try #require(client.reads == [0])
        try await verifyInput()
    }

    func refuse(_ reason: EvidenceIssue) async throws {
        try press("Check")
        try await waitFor("refusal without a source or a jump") {
            self.panel?.visit?.reader?.textView.string == reason.message(for: self.client.name)
        }
        let visit = try #require(panel?.visit)
        try #require(visit.displayed == nil && visit.choices.isEmpty && visit.results.isEmpty)
        try press("Done")
        try await verifyInput()
    }

    func disconnectDuringCheck(afterRequest: Bool) async throws {
        let gate = NotificationGate()
        gate.isHolding = true
        defer { gate.releaseAll() }
        client.beforeRead = { await gate.waitIfHeld() }
        try press("Check")
        let visit = try #require(panel?.visit)
        if afterRequest {
            try await waitFor("a pending result") { gate.count == 1 }
        }
        split.controller.draftPairing?.disconnect()
        try #require(!visit.isCurrent && visit.receipt.record == nil)
        gate.releaseAll()
        if afterRequest {
            try await waitFor("late delivery to a cancelled read") { gate.cancelled == 1 }
        }
        await drainTerminalCallbacks()
        #expect(client.reads == (afterRequest ? [0] : []))
        #expect(panel?.visit == nil && visit.receipt.frozen == nil)
        #expect(visit.reader == nil && visit.displayed == nil)
        #expect(visit.results.isEmpty)
    }
}
