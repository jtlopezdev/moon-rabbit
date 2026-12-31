// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func uploadReplyChecksTheRateLimitWhileTheSuccessfulRerunIsStillLocal() async throws {
        let split = try makeSharingSplit(shell: uploadShell, reader: delayedAnswer)
        let first = try await split.beginUploads()
        let bytes = try await split.sendFirstUpload(first)
        let other = try await split.successfulUpload()
        try await answerFirstUpload(first, beside: other, in: split)
        try await verifyPastedBytes(bytes, at: split.bytes)
        #expect(split.clipboardUnchanged)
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

    private func answerFirstUpload(
        _ first: TerminalSelectionSharing, beside other: TerminalSelectionSharing,
        in split: SharingSplit
    ) async throws {
        let pane = split.destination
        let token = "(\(first.excerpt.id):2)."
        let reply =
            "\u{1b}[2J\u{1b}[HIt requested a 30 second wait.\r\n\(token)\r\nHow long did it actually wait?\r\n"
        let editor = try #require(other.question.currentEditor())
        try Data(reply.utf8).write(to: split.home.appending(path: "reply"), options: .atomic)
        try await expectOutput("actually wait?", in: pane.string)
        try #require(split.window.firstResponder === editor)
        try split.checkSecondDraft(other)
        try await waitFor("the cited request") {
            pane.string.contains(token) && pane.displayedRevision == split.recipient.liveRevision
        }
        try await split.verifyClientWrapping(first, beside: other)
        pane.selectOccurrence(token)
        try split.app.pressSelectionButton("Show line 2", in: split.window)
        try inspectRateLimit(first, in: split)
        #expect(other.lastQueued == nil && other.question.stringValue == "Did it recover?")
    }

    private func inspectRateLimit(_ first: TerminalSelectionSharing, in split: SharingSplit) throws
    {
        let reader = try #require(first.reader)
        let pane = split.destination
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
        try split.perform(.control("Edit Draft"))
        try #require(reader.sidebar?.current === reader)
        try #require(first.question.currentEditor() === split.window.firstResponder)
        try #require(first.question.stringValue == "Why did it stop? Did it wait long enough?")
        try #require(try split.control("Review Draft").isEnabled)
        try #require(!first.choices.isHidden && first.choices.numberOfItems == 2)
        try #require(first.choices.title == "Draft 1 of 2")
        #expect(split.recipientWrites == 2)
    }
}

extension SharingSplit {
    func beginUploads() async throws -> TerminalSelectionSharing {
        window.setContentSize(NSSize(width: 720, height: 482))
        window.setCustomTabTitle("Upload")
        try await waitFor("upload A and the receiving job") {
            destination.string.contains("input-ready")
                && source.string.contains("HTTP 429  Retry-After: 30")
        }
        try fixture.chooseRecipient()
        return try askAboutUpload(
            "upload stopped after 2 attempts\nHTTP 429  Retry-After: 30",
            question: "Why did it stop? Did it wait long enough?")
    }

    fileprivate func askAboutUpload(_ lines: String, question: String) throws
        -> TerminalSelectionSharing
    {
        let source = self.source
        try #require(window.makeFirstResponder(source))
        let range = (source.string as NSString).range(of: lines)
        try #require(range.location != NSNotFound)
        source.setSelectedRange(range)
        try app.pressSelectionButton("Ask", in: window)
        let draft = try #require(window.sharingSidebar?.current?.sharing)
        try #require(draft.excerpt.text == lines)
        try draft.editQuestion(question)
        return draft
    }

    fileprivate func sendFirstUpload(_ draft: TerminalSelectionSharing) async throws -> Data {
        try perform(.control("Exact prompt"))
        let preview = try draft.promptView()
        try #require(preview.string == draft.prompt && !preview.string.contains("private"))
        let bytes = Data("\u{1b}[200~\(preview.string)\u{1b}[201~".utf8)
        let insert = try review()
        try perform(.expect(.undisclosed), .click(insert))
        try await verifyPastedBytes(bytes, at: self.bytes)
        try app.type(.enter, in: destination)
        try await expectOutput("submitted", in: destination.string)
        return bytes + Data([13])
    }

    func successfulUpload() async throws -> TerminalSelectionSharing {
        let source = self.source
        try #require(window.makeFirstResponder(source))
        source.sendText("upload\recho pending-")
        try await waitFor("the next upload and unrelated command") {
            source.string.contains("HTTP 201") && source.string.contains("echo pending-")
        }
        return try askAboutUpload(
            "upload completed on first attempt\nHTTP 201  Created", question: "Did it recover?")
    }

    fileprivate func checkSecondDraft(_ other: TerminalSelectionSharing) throws {
        let collapse = try control("Show Terminal")
        try #require(collapse.imagePosition != .imageOnly && collapse.visibleRect.width > 0)
        try #require(other.choices.selectedItem?.title == "Did it recover? · \(other.excerpt.id)")
        try #require(other.choices.title == "Draft 2 of 2")
        try #require(other.choices.accessibilityValue() as? String == "Draft 2 of 2")
        try captureReview(window, name: "editing-second-upload")
        collapse.performClick(nil)
        let panel = try #require(other.reader?.sidebar?.panel)
        try #require(textValues(in: panel).contains("Draft · Did it recover?"))
        try captureReview(window, name: "pending-second-upload")
        try perform(.control("Show Draft"))
        try #require(panel.sidebar.current?.sharing === other && other.lastQueued == nil)
        try perform(.control("Show Terminal"))
    }

    fileprivate func verifyClientWrapping(
        _ first: TerminalSelectionSharing, beside other: TerminalSelectionSharing
    ) async throws {
        let pane = destination
        for (width, columns) in [(720, 40), (864, 49), (1040, 60)] {
            window.setContentSize(NSSize(width: width, height: 482))
            window.contentView?.layoutSubtreeIfNeeded()
            try #require(pane.columns == columns)
            try await checkDuringTimer(first, beside: other)
        }
        window.setContentSize(NSSize(width: 720, height: 482))
        window.contentView?.layoutSubtreeIfNeeded()
    }

    fileprivate func checkDuringTimer(
        _ first: TerminalSelectionSharing, beside other: TerminalSelectionSharing
    ) async throws {
        let session = recipient
        let view = session.terminal
        let token = "[\(first.excerpt.id):1-\n  2]."
        let update = token.replacingOccurrences(of: "\n", with: "\r\n")
        try await session.presentUpdate("\u{1b}[4;1H\(update)\r\nWorking 45s")
        view.selectOccurrence(token)
        try await session.advanceTimer(
            token: token, for: first, app: app.delegate)
        try app.pressSelectionButton("Show lines 1–2", in: window)
        let reader = try #require(first.reader)
        try #require(reader.textView.accessibilitySelectedText() == first.excerpt.text)
        try #require(reader.status.stringValue == "Lines 1–2")
        try #require(reader.status.accessibilityLabel() == "Showing lines 1–2")
        try #require(reader.sidebar?.panel?.mode == .checking && other.lastQueued == nil)
        try #require(view.rows >= 20)
        try captureReview(window, name: "checking-wrapped-\(view.columns)")
        try returnToPendingDraft(other, from: reader)
    }

    fileprivate func returnToPendingDraft(
        _ draft: TerminalSelectionSharing, from reader: TerminalReading
    ) throws {
        let view = destination
        let panel = try #require(reader.sidebar?.panel)
        if view.columns == 49 {
            try #require(try control("Done").accessibilityPerformPress())
        } else {
            try app.type(.escape, in: reader.textView)
        }
        try #require(window.firstResponder === view)
        try #require(panel.mode == .collapsed && panel.approval == nil)
        try #require(panel.sidebar.current?.sharing === draft)
        try #require(textValues(in: panel).contains("Draft · Did it recover?"))
        try #require(draft.lastQueued == nil && recipientWrites == 2)
    }
}

extension PrismSession {
    fileprivate func advanceTimer(
        token: String, for draft: TerminalSelectionSharing, app: TerminalApplicationDelegate
    ) async throws {
        let view = terminal
        let offer = try #require(TerminalCitation(in: app, view: view))
        let original = try #require(selectionEvidence())
        for time in 46...80 {
            try await presentUpdate("\rWorking \(time)s")
            try #require(view.accessibilitySelectedText() == token)
            try #require(offer.current(in: app) === draft.reader)
            try #require(!original.isCurrent && !original.reveal())
        }
        receiveFrames("\rWorking 81s")
        try #require(!original.isCurrent && offer.current(in: app) == nil)
        try #require(view.displayedRevision != liveRevision)
    }
}
