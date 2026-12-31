// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func claimAndQualifierStayVisibleBesideTheCitedUpload(long: Bool) async throws {
        let split = try makeSharingSplit(shell: uploadShell)
        let first = try await split.beginUploads()
        let paste = Data("\u{1b}[200~\(first.prompt)\u{1b}[201~".utf8)
        try split.review().performClick(nil)
        try await verifyPastedBytes(paste, at: split.bytes)
        try split.app.type(.enter, in: split.destination)
        let pending = try await split.successfulUpload()
        let model = ClaimScreen(id: first.excerpt.id, long: long)
        try await showClaim(model, whileEditing: pending, in: split)
        try compareClaim(model, against: first, in: split)
        try #require(first.reader?.sidebar?.current?.sharing === pending)
        try #require(pending.lastQueued == nil && pending.question.stringValue == "Did it recover?")
        try await verifyPastedBytes(paste + Data([13]), at: split.bytes)
        try split.perform(.type(.x, in: split.destination), .expect(.writes(3)))
        try await split.finishUploadCommand()
        try await verifyPastedBytes(paste + Data([13, 120]), at: split.bytes)
    }

    private struct ClaimScreen {
        let lines = [
            "The server requested a 30-second",
            "delay. The excerpt doesn't show how",
            "long the client actually waited",
        ]
        let followUp = "How much time elapsed between attempts?"
        let id: String
        let long: Bool
        var token: String { "(\(id):1-2)." }
        var name: String { long ? "claim-long" : "claim-short" }
        var display: String {
            let reply = (lines + [token, "", followUp]).joined(separator: "\r\n")
            let row = long ? 2 : 14
            return "\u{1b}[2J\u{1b}[\(row);1H\(reply)\u{1b}[21;1HWorking 28s\u{1b}[24;1HReply> "
        }
    }

    private func showClaim(
        _ claim: ClaimScreen, whileEditing draft: TerminalSelectionSharing, in split: SharingSplit
    ) async throws {
        let pane = split.destination
        let editor = try #require(draft.question.currentEditor())
        try await split.recipient.presentUpdate("Waiting")
        try split.perform(.expect(.focused(editor)), .control("Show Terminal"))
        try #require(pane.rows == 24 && pane.columns == 40)
        try await split.recipient.presentUpdate(claim.display)
        pane.selectOccurrence(claim.token)
        try #require(pane.accessibilitySelectedText() == claim.token)
        try visibleClaim(claim, in: pane)
        try captureReview(split.window, name: claim.name + "-before")
    }

    private func compareClaim(
        _ claim: ClaimScreen, against draft: TerminalSelectionSharing, in split: SharingSplit
    ) throws {
        let pane = split.destination
        let offset = split.recipient.machine.scrolledBack
        try split.app.pressSelectionButton("Show lines 1–2", in: split.window)
        let reader = try #require(draft.reader)
        try #require(reader.textView.accessibilitySelectedText() == draft.excerpt.text)
        try #require(!reader.textView.isHiddenOrHasHiddenAncestor)
        try #require(reader.status.stringValue == "Lines 1–2")
        let panel = try #require(reader.sidebar?.panel)
        try #require(!pane.frame.intersects(panel.frame) && panel.keepsAnswerTop == claim.long)
        try #require(pane.rows == (claim.long ? 24 : 20))
        let visible = pane.bounds.intersection(pane.visibleRect)
        try #require(Int(visible.height / pane.minimumViewportSize.height) == 20)
        if claim.long {
            try #require(pane.frame.height == pane.minimumViewportSize.height * 20)
            #expect(pane.clipsToBounds && pane.bounds.contains(pane.visibleRect))
        }
        try captureReview(split.window, name: claim.name + "-check")
        try visibleClaim(claim, in: pane)
        try #require(split.recipient.machine.scrolledBack == offset)
        try split.app.type(.escape, in: reader.textView)
        try #require(split.window.firstResponder === pane && pane.rows == 24)
        try #require(split.recipient.machine.scrolledBack == offset)
    }

    private func visibleClaim(_ claim: ClaimScreen, in pane: PrismTerminalView) throws {
        let window = try #require(pane.window)
        let chrome = try #require(pane.superview)
        for text in claim.lines + [claim.token, claim.followUp] {
            let range = (pane.string as NSString).range(of: text)
            try #require(range.location != NSNotFound, "Lost \(text) with \(pane.rows) rows")
            let screen = pane.firstRect(forCharacterRange: range, actualRange: nil)
            let rect = pane.convert(window.convertFromScreen(screen), from: nil)
            try #require(!rect.isEmpty && pane.visibleRect.intersection(pane.bounds).contains(rect))
            let middle = NSPoint(x: rect.midX, y: rect.midY)
            let hit = chrome.hitTest(pane.convert(middle, to: chrome.superview))
            try #require(hit === pane, "Covered \(text)")
        }
    }

    @Test
    func checkingAnOlderAnswerLeavesScrollbackAndReleasesTheGridBeforeTyping() async throws {
        let split = try await pairedSplit(size: NSSize(width: 720, height: 482))
        let reader = try split.fixture.shareAndResume()
        let draft = try #require(reader.sharing)
        let claim = ClaimScreen(id: draft.excerpt.id, long: true)
        try split.perform(.control("Show Terminal"))
        try await split.recipient.presentUpdate(claim.display + "\r\nlater")
        split.recipient.scroll(by: 1)
        let pane = split.destination
        try #require(split.recipient.machine.scrolledBack == 1)
        try #require(split.window.makeFirstResponder(pane))
        try compareFromHistory(claim, in: split)
        try split.perform(.expect(.undisclosed), .type(.x, in: pane))
        try await verifyPastedBytes(Data([120]), at: split.bytes)
    }

    private func compareFromHistory(_ claim: ClaimScreen, in split: SharingSplit) throws {
        let pane = split.destination
        let panel = try #require(split.panel)
        let initialFrame = pane.frame
        let clips = pane.clipsToBounds
        pane.selectOccurrence(claim.token)
        try split.app.pressSelectionButton("Show lines 1–2", in: split.window)
        try #require(panel.keepsAnswerTop)
        try visibleClaim(claim, in: pane)
        for _ in 0..<2 {
            try split.perform(.control("Prompt"))
            try #require(!pane.frame.intersects(panel.frame))
            try #require(pane.rows == 24 && split.recipient.machine.scrolledBack == 1)
        }
        try visibleClaim(claim, in: pane)
        try #require(split.window.makeFirstResponder(pane))
        try #require(panel.mode == .collapsed && !panel.keepsAnswerTop)
        try #require(pane.frame == initialFrame && pane.rows == 24 && pane.clipsToBounds == clips)
        try #require(split.recipient.machine.scrolledBack == 1)
    }
}
