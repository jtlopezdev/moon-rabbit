// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func uploadReplyChecksTheRateLimitWhileTheSuccessfulRerunIsStillLocal() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try uploadShell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(delayedAnswer(in: home))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let first = try await beginUploads(in: split)
        let bytes = try await sendFirstUpload(first, in: split)
        let other = try await successfulUpload(in: split)
        try await answerFirstUpload(first, beside: other, in: split)
        try await verifyPastedBytes(bytes, at: split.bytes)
        #expect(fixture.board.changeCount == split.changes)
    }

    func beginUploads(in split: SharingSplit) async throws -> TerminalSelectionSharing {
        let fixture = split.fixture
        split.window.setContentSize(NSSize(width: 720, height: 482))
        split.window.setCustomTabTitle("Upload")
        try await waitFor("upload A and the receiving job") {
            split.recipient.terminal.string.contains("input-ready")
                && split.human.terminal.string.contains("HTTP 429  Retry-After: 30")
        }
        try fixture.chooseRecipient()
        return try askAboutUpload(
            "upload stopped after 2 attempts\nHTTP 429  Retry-After: 30", in: split,
            question: "Why did it stop? Did it wait long enough?")
    }

    func uploadShell(in home: URL) throws -> ShellLaunchPlan {
        let launch = try SharingSplit.shell(in: home)
        let script = #"""
            bindkey -e
            print 'private A'
            print 'upload stopped after 2 attempts'
            print 'HTTP 429  Retry-After: 30'
            print 'private A'
            upload() {
                printf '\033[2J\033[H'
                print 'private B'
                print 'upload completed on first attempt'
                print 'HTTP 201  Created'
                print 'private B'
            }
            PROMPT='%F{5}❯%f '
            """#
        try script.write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        return launch
    }

    private func askAboutUpload(_ lines: String, in split: SharingSplit, question: String) throws
        -> TerminalSelectionSharing
    {
        let source = split.human.terminal
        try #require(split.window.makeFirstResponder(source))
        let range = (source.string as NSString).range(of: lines)
        try #require(range.location != NSNotFound)
        source.setSelectedRange(range)
        try split.fixture.app.pressSelectionButton("Ask", in: split.window)
        let draft = try #require(split.window.sharingSidebar?.current?.sharing)
        try #require(draft.excerpt.text == lines)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText(question, replacementRange: editor.selectedRange())
        return draft
    }

    private func sendFirstUpload(_ draft: TerminalSelectionSharing, in split: SharingSplit)
        async throws -> Data
    {
        try split.control("Exact prompt").performClick(nil)
        let preview = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        try #require(preview.string == draft.prompt && !preview.string.contains("private"))
        let bytes = Data("\u{1b}[200~\(preview.string)\u{1b}[201~".utf8)
        let insert = try split.review()
        try split.checkUndisclosed()
        insert.performClick(nil)
        try await verifyPastedBytes(bytes, at: split.bytes)
        try split.fixture.app.type("\r", keyCode: 36, in: split.recipient.terminal)
        try await waitFor("a single submitted question") {
            split.recipient.terminal.string.contains("submitted")
        }
        return bytes + Data([13])
    }

    func successfulUpload(in split: SharingSplit) async throws -> TerminalSelectionSharing {
        let source = split.human.terminal
        try #require(split.window.makeFirstResponder(source))
        source.sendText("upload\recho pending-")
        try await waitFor("the next upload and unrelated command") {
            source.string.contains("HTTP 201") && source.string.contains("echo pending-")
        }
        return try askAboutUpload(
            "upload completed on first attempt\nHTTP 201  Created", in: split,
            question: "Did it recover?")
    }

    private func answerFirstUpload(
        _ first: TerminalSelectionSharing, beside other: TerminalSelectionSharing,
        in split: SharingSplit
    ) async throws {
        let pane = split.recipient.terminal
        let token = "(\(first.excerpt.id):2)."
        let reply =
            "\u{1b}[2J\u{1b}[HIt requested a 30 second wait.\r\n\(token)\r\nHow long did it actually wait?\r\n"
        let editor = try #require(other.question.currentEditor())
        try Data(reply.utf8).write(to: split.home.appending(path: "reply"), options: .atomic)
        try await waitFor("the delayed 429 reply") { pane.string.contains("actually wait?") }
        try #require(split.window.firstResponder === editor)
        try checkSecondDraft(other, in: split)
        try await waitFor("the cited request") {
            pane.string.contains(token) && pane.displayedRevision == split.recipient.liveRevision
        }
        try await verifyClientWrapping(first, beside: other, in: split)
        pane.setSelectedRange((pane.string as NSString).range(of: token))
        try split.fixture.app.pressSelectionButton("Show line 2", in: split.window)
        try inspectRateLimit(first, in: split)
        #expect(other.lastQueued == nil && other.question.stringValue == "Did it recover?")
    }

    private func checkSecondDraft(_ other: TerminalSelectionSharing, in split: SharingSplit) throws
    {
        let collapse = try split.control("Show Terminal")
        try #require(collapse.imagePosition != .imageOnly && collapse.visibleRect.width > 0)
        try #require(other.choices.selectedItem?.title == "Did it recover? · \(other.excerpt.id)")
        try #require(other.choices.title == "Draft 2 of 2")
        try #require(other.choices.accessibilityValue() as? String == "Draft 2 of 2")
        try captureReview(split.window, name: "editing-second-upload")
        collapse.performClick(nil)
        let panel = try #require(other.reader?.sidebar?.panel)
        try #require(textValues(in: panel).contains("Draft · Did it recover?"))
        try captureReview(split.window, name: "pending-second-upload")
        try split.control("Show Draft").performClick(nil)
        try #require(panel.sidebar.current?.sharing === other && other.lastQueued == nil)
        try split.control("Show Terminal").performClick(nil)
    }

    private func verifyClientWrapping(
        _ first: TerminalSelectionSharing, beside other: TerminalSelectionSharing,
        in split: SharingSplit
    ) async throws {
        let pane = split.recipient.terminal
        for (width, columns) in [(720, 40), (864, 49), (1040, 60)] {
            split.window.setContentSize(NSSize(width: width, height: 482))
            split.window.contentView?.layoutSubtreeIfNeeded()
            try #require(pane.columns == columns)
            try await checkDuringTimer(first, beside: other, in: split)
        }
        split.window.setContentSize(NSSize(width: 720, height: 482))
        split.window.contentView?.layoutSubtreeIfNeeded()
    }

    private func checkDuringTimer(
        _ first: TerminalSelectionSharing, beside other: TerminalSelectionSharing,
        in split: SharingSplit
    ) async throws {
        let session = split.recipient
        let view = session.terminal
        let token = "[\(first.excerpt.id):1-\n  2]."
        let update = token.replacingOccurrences(of: "\n", with: "\r\n")
        try await session.presentUpdate("\u{1b}[4;1H\(update)\r\nWorking 45s")
        view.setSelectedRange((view.string as NSString).range(of: token))
        try await advanceTimer(
            in: session, token: token, for: first, app: split.fixture.app.delegate)
        try split.fixture.app.pressSelectionButton("Show lines 1–2", in: split.window)
        let reader = try #require(first.reader)
        try #require(reader.textView.accessibilitySelectedText() == first.excerpt.text)
        try #require(reader.status.stringValue == "Lines 1–2")
        try #require(reader.status.accessibilityLabel() == "Showing lines 1–2")
        try #require(reader.sidebar?.panel?.mode == .checking && other.lastQueued == nil)
        try #require(view.rows >= 20)
        try captureReview(split.window, name: "checking-wrapped-\(view.columns)")
        try returnToPendingDraft(other, from: reader, in: split)
    }

    private func advanceTimer(
        in session: PrismSession, token: String, for draft: TerminalSelectionSharing,
        app: TerminalApplicationDelegate
    ) async throws {
        let view = session.terminal
        let offer = try #require(TerminalCitation(in: app, view: view))
        let original = try #require(session.selectionEvidence())
        for time in 46...80 {
            try await session.presentUpdate("\rWorking \(time)s")
            try #require(view.accessibilitySelectedText() == token)
            try #require(offer.current(in: app) === draft.reader)
            try #require(!original.isCurrent && !original.reveal())
        }
        session.dataReceived(slice: Array("\rWorking 81s".utf8)[...])
        try #require(!original.isCurrent && offer.current(in: app) == nil)
        try #require(view.displayedRevision != session.liveRevision)
    }

    private func returnToPendingDraft(
        _ draft: TerminalSelectionSharing, from reader: TerminalReading, in split: SharingSplit
    ) throws {
        let view = split.recipient.terminal
        let panel = try #require(reader.sidebar?.panel)
        if view.columns == 49 {
            try #require(try split.control("Done").accessibilityPerformPress())
        } else {
            try split.fixture.app.type("\u{1b}", keyCode: 53, in: reader.textView)
        }
        try #require(split.window.firstResponder === view)
        try #require(panel.mode == .collapsed && panel.approval == nil)
        try #require(panel.sidebar.current?.sharing === draft)
        try #require(textValues(in: panel).contains("Draft · Did it recover?"))
        try #require(draft.lastQueued == nil && split.recipient.process.sendCount == 2)
    }

    private func inspectRateLimit(_ first: TerminalSelectionSharing, in split: SharingSplit) throws
    {
        let reader = try #require(first.reader)
        let pane = split.recipient.terminal
        try #require(!pane.isHiddenOrHasHiddenAncestor && pane.string.contains("actually wait?"))
        try #require(reader.textView.accessibilitySelectedText() == "HTTP 429  Retry-After: 30")
        try #require(first.question.isHiddenOrHasHiddenAncestor && first.disclosure.scroll.isHidden)
        try #require(reader.status.stringValue == "Line 2")
        try #require(reader.status.accessibilityLabel() == "Showing line 2")
        try expectCheckedLineContrast(reader.status)
        try captureReview(split.window, name: "checking-first-upload")
        let prompt = try split.control("Prompt")
        try #require(prompt.image == nil && prompt.accessibilityLabel() == "Exact prompt")
        try #require(prompt.visibleRect.width >= prompt.intrinsicContentSize.width)
        try split.control("Edit Draft").performClick(nil)
        try #require(reader.sidebar?.current === reader)
        try #require(first.question.currentEditor() === split.window.firstResponder)
        try #require(first.question.stringValue == "Why did it stop? Did it wait long enough?")
        try #require(try split.control("Review Draft").isEnabled)
        try #require(!first.choices.isHidden && first.choices.numberOfItems == 2)
        try #require(first.choices.title == "Draft 1 of 2")
        #expect(split.recipient.process.sendCount == 2)
    }
}
