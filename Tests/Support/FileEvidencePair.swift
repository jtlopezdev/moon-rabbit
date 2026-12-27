// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

/// Use real terminal input on both sides. Only the file client's journal
/// is scripted. No production menu can launch this client.
@MainActor
final class FileEvidencePair {
    let split: SharingSplit
    let client = FileEvidenceClient()
    let draft: TerminalSelectionSharing
    private var expected = Data()
    private var writes = 0
    var panel: TerminalDraftPanel? { split.window.sharingSidebar?.panel }

    init(split: SharingSplit) async throws {
        self.split = split
        try await waitFor("the foreground file fixture") {
            split.recipient.terminal.string.contains("input-ready")
        }
        let pairing = try #require(split.controller.draftPairing)
        let choice = try #require(pairing.candidate())
        pairing.choose(choice, evidence: client)
        try #require(pairing.recipient === choice)
        try await split.begin()
        let reading = try split.fixture.open("Ask About Selection…")
        draft = try #require(reading.sharing)
        try #require(draft.excerpt.text == SharingSplit.selected)
    }

    func press(_ name: String) throws {
        let button = try split.control(name)
        try #require(button.accessibilityPerformPress())
    }

    func paste() async throws -> Data {
        if panel?.expanded == false { try press("Show Draft") }
        let prompt = draft.prompt
        try press("Review Draft")
        try await waitFor("an insert button after the journal boundary") {
            self.panel?.insertButton != nil
        }
        let approved = Data(prompt.utf8)
        try #require(client.preparations.last == approved)
        try await verifyInput()
        try press("Insert Draft")
        expected.append(Data("\u{1b}[200~\(prompt)\u{1b}[201~".utf8))
        writes += 1
        try await verifyInput()
        try #require(split.window.firstResponder === split.recipient.terminal)
        try #require(panel?.checkedPaste?.button?.isEnabled == false)
        try #require(draft.lastQueued?.prompt.utf8.elementsEqual(approved) == true)
        return approved
    }

    func submit(_ files: [String], answer: String) async throws {
        let approved = try await paste()
        let receipt = try #require(panel?.checkedPaste)
        client.entries.append(.init(approved: approved, answer: answer, files: files))
        try await sendReturn()
        try await waitFor("the separately submitted paste") { receipt.button?.isEnabled == true }
        try #require(panel?.checkedPaste === receipt)
    }

    func ordinary() async throws {
        let message = "unrelated"
        split.recipient.terminal.sendText(message)
        writes += 1
        expected.append(Data(message.utf8))
        try await verifyInput()
        client.entries.append(
            .init(approved: Data(message.utf8), answer: message, files: ["private"]))
        try await sendReturn()
    }

    func sendReturn() async throws {
        try split.fixture.app.type("\r", keyCode: UInt16(kVK_Return), in: split.recipient.terminal)
        expected.append(13)
        writes += 1
        try await verifyInput()
    }

    func verifyInput() async throws {
        try await split.recipient.verifyRecordedInput(expected, writes: writes, at: split.bytes)
        try split.fixture.keyboard.check()
        try #require(split.fixture.board.changeCount == split.changes)
    }

    func verifyNoQuotedResult() async throws {
        try press("Check")
        try await waitFor("the reply without a literal quote") {
            self.panel?.visit?.reader?.textView.string
                == "No exact quote. Choose a source to read."
        }
        let visit = try #require(panel?.visit)
        try #require(visit.displayed == nil && visit.selectedView == nil)
        try #require(client.reads == [0])
        try await verifyInput()
        try press("Done")
    }

    func inspect(_ action: String, _ name: String, file: String) async throws {
        try press(action)
        try await waitFor("the checked file") { self.panel?.visit?.displayed != nil }
        let visit = try #require(panel?.visit)
        let passage = try #require(visit.displayed)
        let selected = try #require(visit.selectedView)
        let row = try #require(passage.row)
        try #require(passage.run?.name == name && passage.source?.id == .init(file))
        try #require(passage.details == nil && passage.source?.command == nil)
        try #require(visit.sourcePicker?.menu?.item(withTitle: "Command and exit status") == nil)
        try #require(
            visit.sourcePicker?.accessibilityValue() as? String == "\(name) · \(file) · Line 2")
        try #require(row.number == 2 && selected.selectedRange() == row.range)
        try #require((selected.string as NSString).substring(with: row.range) == "limit = 25")
        _ = try assertVisibleGlyphs(row.range, in: selected)
        try await verifyInput()
    }

    func verifyReturnToShell() async throws {
        try press("Done")
        try #require(split.window.firstResponder === split.human.terminal)
        try split.fixture.app.type("z", keyCode: UInt16(kVK_ANSI_Z), in: split.human.terminal)
        try await waitFor("the next key in the original command") {
            (try? Data(contentsOf: self.split.input)) == Data((SharingSplit.command + "z").utf8)
        }
        try await verifyInput()
    }
}

extension TerminalWindowTests {
    func withFileEvidence(_ trial: @MainActor (FileEvidencePair) async throws -> Void) async throws
    {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let pair = try await FileEvidencePair(split: split)
        try await trial(pair)
    }
}
