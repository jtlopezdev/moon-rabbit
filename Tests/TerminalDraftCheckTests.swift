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
        split.window.setContentSize(NSSize(width: 720, height: 482))
        split.window.setCustomTabTitle("Upload")
        try await waitFor("upload A and the receiving job") {
            split.recipient.terminal.string.contains("input-ready")
                && split.human.terminal.string.contains("Retry-After: 30")
        }
        try fixture.chooseRecipient()
        let first = try askAboutUpload(
            "POST /upload HTTP 429\nRetry-After: 30", in: split,
            question: "Why did it retry?")
        let bytes = try await sendFirstUpload(first, in: split)
        let other = try await successfulUpload(in: split)
        try await answerFirstUpload(first, beside: other, in: split)
        try await verifyPastedBytes(bytes, at: split.bytes)
        #expect(fixture.board.changeCount == split.changes)
    }

    private func uploadShell(in home: URL) throws -> ShellLaunchPlan {
        let launch = try SharingSplit.shell(in: home)
        let script = #"""
            bindkey -e
            print 'private A'
            print 'POST /upload HTTP 429'
            print 'Retry-After: 30'
            print 'private A'
            upload() {
                printf '\033[2J\033[H'
                print 'private B'
                print 'POST /upload HTTP 201'
                print 'upload complete'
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

    private func successfulUpload(in split: SharingSplit) async throws -> TerminalSelectionSharing {
        let source = split.human.terminal
        try #require(split.window.makeFirstResponder(source))
        source.sendText("upload\recho pending-")
        try await waitFor("the next upload and unrelated command") {
            source.string.contains("HTTP 201") && source.string.contains("echo pending-")
        }
        return try askAboutUpload(
            "POST /upload HTTP 201\nupload complete", in: split,
            question: "Did it succeed?")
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
        try split.control("Show Terminal").performClick(nil)
        let panel = try #require(other.reader?.sidebar?.panel)
        try #require(textValues(in: panel).contains("Did it succeed?"))
        try split.control("Show Draft").performClick(nil)
        try #require(panel.sidebar.current?.sharing === other && other.lastQueued == nil)
        try split.control("Show Terminal").performClick(nil)
        try await waitFor("the cited request") {
            pane.string.contains(token) && pane.displayedRevision == split.recipient.liveRevision
        }
        pane.setSelectedRange((pane.string as NSString).range(of: token))
        try split.fixture.app.pressSelectionButton("Show line 2", in: split.window)
        try inspectRateLimit(first, in: split)
        #expect(other.lastQueued == nil && other.question.stringValue == "Did it succeed?")
    }

    private func inspectRateLimit(_ first: TerminalSelectionSharing, in split: SharingSplit) throws
    {
        let reader = try #require(first.reader)
        let pane = split.recipient.terminal
        try #require(!pane.isHiddenOrHasHiddenAncestor && pane.string.contains("actually wait?"))
        try #require(reader.textView.accessibilitySelectedText() == "Retry-After: 30")
        try #require(first.question.isHiddenOrHasHiddenAncestor && first.disclosure.scroll.isHidden)
        try #require(reader.status.stringValue == "Showing line 2")
        try captureReview(split.window, name: "checking-first-upload")
        try split.control("Edit Draft").performClick(nil)
        try #require(first.question.currentEditor() === split.window.firstResponder)
        try #require(first.question.stringValue == "Why did it retry?")
        try #require(try split.control("Review Draft").isEnabled)
        try #require(!first.choices.isHidden && first.choices.numberOfItems == 2)
        #expect(split.recipient.process.sendCount == 2)
    }
}
