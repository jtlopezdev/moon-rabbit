// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

/// Use real terminal input on both sides. Only the file client's journal
/// is scripted. No production menu can launch this client.
@MainActor
final class FileEvidencePair: EvidenceScenario {
    var clientName: String { client.name }
    let split: SharingSplit
    let client = FileEvidenceClient()
    let draft: TerminalSelectionSharing
    var expected = Data()
    var writes = 0
    var panel: TerminalDraftPanel? { split.panel }

    init(split: SharingSplit) async throws {
        self.split = split
        try await eventually(split.destination.string.contains("input-ready"))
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
        let priorCount = client.preparations.count
        try press("Review Draft")
        // AppKit can retain the detached button from the previous review.
        let pending = try #require(panel?.preflight)
        await pending.value
        try #require(panel?.insertButton?.window === split.window)
        try #require(client.preparations.count == priorCount + 1)
        let approved = Data(prompt.utf8)
        try #require(client.preparations.last == approved)
        try await verifyInput()
        try press("Insert Draft")
        try await verifyPaste(prompt)
        try #require(split.window.firstResponder === split.destination)
        try #require(panel?.checkedPaste?.button?.isEnabled == false)
        try #require(draft.lastQueued?.prompt.utf8.elementsEqual(approved) == true)
        return approved
    }

    func submit(_ files: [String], answer: String) async throws {
        let reads = client.reads
        let approved = try await paste()
        #expect(client.reads == reads)
        let receipt = try #require(panel?.checkedPaste)
        client.entries.append(.init(approved: approved, answer: answer, files: files))
        try await sendReturn()
        try await waitFor("the separately submitted paste") { receipt.button?.isEnabled == true }
        try #require(panel?.checkedPaste === receipt)
        #expect(client.reads == reads)
    }

    func ordinary() async throws {
        let message = "unrelated"
        split.destination.sendText(message)
        try await verifyWrite(message)
        client.entries.append(
            .init(approved: Data(message.utf8), answer: message, files: ["private"]))
        try await sendReturn()
    }

    func sendReturn() async throws {
        try split.app.type(.enter, in: split.destination)
        try await verifyWrite("\r")
    }

    func verifyInput() async throws {
        try await split.recipient.verifyRecordedInput(expected, writes: writes, at: split.bytes)
        try split.fixture.keyboard.check()
        try #require(split.clipboardUnchanged)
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

    func verifyReturnToShell() async throws {
        try press("Done")
        try split.perform(.expect(.focused(split.source)), .type(.z, in: split.source))
        try await waitFor("the next key in the original command") {
            (try? Data(contentsOf: self.split.input)) == Data((SharingSplit.command + "z").utf8)
        }
        try await verifyInput()
    }
}

extension EvidenceVisit {
    func checkFile(_ file: String, _ name: String, _ location: SourceLocation) throws {
        let row = try #require(displayed, sourceLocation: location)
        try #require(row.run?.name == name, sourceLocation: location)
        try #require(row.details == nil && row.source?.command == nil, sourceLocation: location)
        let command = sourcePicker?.menu?.item(withTitle: "Command and exit status")
        try #require(command == nil, sourceLocation: location)
        let label = "\(name) · \(file) · Line 2"
        let actual = sourcePicker?.accessibilityValue() as? String
        try #require(actual == label, sourceLocation: location)
    }
}
