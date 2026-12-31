// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below])
    func pairedReviewKeepsTheLiveGridAndInsertsOnlyOnce(direction: SplitDirection) async throws {
        let split = try makeSharingSplit(
            direction: direction, reader: { SharingSplit.reader(in: $0) })
        if direction == .right { split.window.setContentSize(NSSize(width: 1140, height: 780)) }
        split.window.contentView?.layoutSubtreeIfNeeded()
        try await split.pair()
        let frame = split.window.frame
        let humanGrid = split.human.machine.size
        let divider = split.window.splitDividerFraction
        let draft = try split.ask()
        try split.checkUndisclosed()
        try split.checkPairedLayout(compact: direction == .below)
        try await split.complete()
        try await split.pasteExactlyOnce(draft: draft)
        try split.checkReceipt(draft: draft)
        #expect(split.window.frame == frame && split.window.workspaceFrame == frame)
        #expect(
            split.window.splitDividerFraction == divider && split.window.splitDirection == direction
        )
        #expect(split.human.machine.size == humanGrid)
    }

    @Test
    func aWrappedQuestionLeavesBothNumberedLinesVisibleInLastPaste() async throws {
        let split = try makeSharingSplit(shell: uploadShell)
        let draft = try await split.beginUploads()
        let editor = try draft.editQuestion()
        editor.selectAll(nil)
        editor.insertText(
            "How long did the client actually wait before retrying?",
            replacementRange: editor.selectedRange())
        let prompt = draft.prompt
        try #require(prompt.utf8.count == 250 && !prompt.contains("private"))
        let bytes = Data("\u{1b}[200~\(prompt)\u{1b}[201~".utf8)
        let insert = try split.review()
        try split.perform(.expect(.undisclosed), .click(insert))
        try await verifyPastedBytes(bytes, at: split.bytes)
        try split.inspectWrappedPrompt(draft)
        try await verifyPastedBytes(bytes, at: split.bytes)
    }

    @Test
    func pairingAnOpenDraftAndChangingPanesPreservesItsEditor() async throws {
        let home = try temporaryHome()
        let first = ShellLaunchPlan(
            executable: "/bin/sh",
            arguments: ["-c", #"printf '\033[?2004hsource'; IFS= read -r line"#],
            argumentZero: "sh", directory: home.path)
        let fixture = SelectionFixture(plan: sharedForegroundReader(first)).scoped()
        let job = sharedForegroundReader(SharingSplit.reader(in: home))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let pane = split.source
        try await eventually(
            pane.string.contains("source") && split.destination.string.contains("input-ready"))
        split.controller.focusOtherPane()
        pane.setSelectedRange(NSRange(location: 0, length: 6))
        let (reader, draft) = try fixture.openQuestion()
        try draft.editQuestion("Question")
        try split.checkDestinationChange(reader: reader, draft: draft)
    }

    @Test
    func closingThePairedTabRetiresApprovalAndDetachesOnce() async throws {
        let split = try await pairedSplit(reader: { SharingSplit.reader(in: $0) })
        let draft = try split.ask()
        let reader = try #require(draft.reader)
        let confirm = try split.review()
        split.window.close()
        try split.perform(.click(confirm), .expect(.undisclosed))
        let host = try #require(reader.hostWindow as? TerminalReadingWindow)
        #expect(split.window.sharingSidebar == nil && split.controller.draftPairing == nil)
        #expect(split.app.delegate.readers.windows == [host])
        #expect(reader.view.window === host && reader.sidebar == nil)
        #expect(reader.sharing === draft && draft.question.stringValue == "Why?")
        #expect(!draft.disclosure.scroll.isHidden)
        #expect(alertButton("Review Draft", in: reader.view) == nil)
        #expect(alertButton("Copy for Agent", in: reader.view) != nil)
        host.close()
        #expect(split.app.delegate.readers.drafts.isEmpty)
    }
}

extension SharingSplit {
    fileprivate func checkPairedLayout(compact: Bool) throws {
        window.contentView?.layoutSubtreeIfNeeded()
        let panel = try #require(window.sharingSidebar?.panel)
        try #require(panel.expanded && panel.superview === recipient.view.superview)
        try #require(window.firstResponder === human.view)
        try #require(try control("Copy for Agent").keyEquivalent == "\r")
        try #require(try destinationMenu().item(withTitle: "Disconnect")?.isEnabled == true)
        #expect(recipient.view.isHidden == compact)
        if !compact {
            #expect(!panel.frame.intersects(recipient.view.frame))
            #expect(destination.rows > 4)
        }
    }

    fileprivate func pasteExactlyOnce(draft: TerminalSelectionSharing) async throws {
        let preview = try draft.promptView()
        let value = SharedExcerpt(id: draft.excerpt.id, text: SharingSplit.selected)
        let prompt = value.prompt(question: "Why?")
        try #require(preview.string.utf8.elementsEqual(prompt.utf8))
        let humanSends = human.process.sendCount
        let insert = try review()
        try checkUndisclosed()
        let menu = try fixture.insertionMenu()
        try #require(menu.items.first?.title == "Review in the chosen pane")
        try #require(menu.items.first?.isEnabled == false)
        try perform(.click(insert), .expect(.writes(1)), .click(insert), .expect(.writes(1)))
        try #require(human.process.sendCount == humanSends)
        try await verifyPastedBytes(Data("\u{1b}[200~\(prompt)\u{1b}[201~".utf8), at: bytes)
        #expect(human.process.sendCount == humanSends)
        #expect(clipboardUnchanged)
        #expect(try Data(contentsOf: input) == Data((SharingSplit.command + "xx\r").utf8))
    }

    fileprivate func checkReceipt(draft: TerminalSelectionSharing) throws {
        let panel = try #require(self.panel)
        try #require(!panel.expanded && panel.approval == nil)
        #expect(panel.frame.height == DraftPaneLayout.bar)
        #expect(window.firstResponder === destination)
        #expect(textValues(in: panel).contains("Paste queued"))
        #expect(draft.lastQueued?.prompt == draft.prompt)
        #expect(draft.reader?.status.isHidden == true)
        #expect(draft.reader?.status.accessibilityLabel()?.contains("submit") == true)
        try inspectCompactReceipt(draft: draft)
        try control("Show Draft").performClick(nil)
        try #require(panel.expanded && window.firstResponder === draft.reader?.textView)
        #expect(draft.reader?.textView.string == SharingSplit.selected)
        #expect(draft.question.stringValue == "Why?")
        try perform(.control("Show Terminal"))
        #expect(!panel.expanded && window.firstResponder === destination)
        #expect(recipientWrites == 1 && !controller.needsInput)
    }

    fileprivate func inspectCompactReceipt(draft: TerminalSelectionSharing) throws {
        let panel = try #require(self.panel)
        try perform(.control("Last paste"))
        let text = try draft.promptView()
        try #require(panel.mode == .checking && !text.isHiddenOrHasHiddenAncestor)
        try #require(text.string.utf8.elementsEqual(draft.prompt.utf8))
        try #require(draft.reader?.status.stringValue == "Last paste")
        try #require(draft.reader?.status.accessibilityLabel() == "Last pasted prompt")
        try #require(text.accessibilityLabel() == "Last pasted prompt")
        try #require(draft.question.isHiddenOrHasHiddenAncestor)
        try perform(.control("Done"))
        try #require(!panel.expanded && window.firstResponder === destination)
        #expect(recipientWrites == 1)
    }

    fileprivate func inspectWrappedPrompt(_ draft: TerminalSelectionSharing) throws {
        try perform(.control("Last paste"))
        window.contentView?.layoutSubtreeIfNeeded()
        let text = try draft.promptView()
        try #require(text.accessibilityLabel() == "Last pasted prompt")
        try #require(text.string.utf8.elementsEqual(draft.prompt.utf8))
        try #require(draft.disclosure.scroll.frame.height == 168)
        try #require(window.sharingSidebar?.panel?.frame.height == 272)
        try captureReview(window, name: "wrapped-question")
        for line in [
            "Question", "1 | upload stopped after 2 attempts", "2 | HTTP 429  Retry-After: 30",
        ] {
            let range = (text.string as NSString).range(of: line)
            try #require(range.location != NSNotFound)
            let rect = try text.fullGlyph(at: NSMaxRange(range) - 1)
            try #require(!rect.isEmpty)
            let visible = draft.disclosure.scroll.documentVisibleRect
            #expect(visible.contains(rect), "\(line) at \(rect) in \(visible)")
        }
        try perform(.control("Done"))
        #expect(window.firstResponder === destination)
        #expect(recipientWrites == 1)
    }

    fileprivate func checkDestinationChange(
        reader: TerminalReading, draft: TerminalSelectionSharing
    ) throws {
        let host = window
        let frame = host.workspaceFrame
        controller.focusOtherPane()
        let menu = try fixture.insertionMenu()
        let old = try #require(menu.items.first)
        try #require(old.isEnabled)
        try fixture.chooseRecipient()
        try #require(host.frame == frame && reader.sidebar?.panel != nil)
        app.delegate.insertSharedSelection(old)
        try checkUndisclosed()
        try changeToLeft()
        try #require(reader.sidebar?.recipient?.pane?.session === human)
        try #require(reader.sidebar?.panel?.superview === human.view.superview)
        #expect(human.process.sendCount == 0)
        #expect(reader.sharing === draft && draft.question.stringValue == "Question")
        #expect(reader.textView.string == "source")
        try checkUndisclosed()
        try disconnect()
        try #require(reader.sidebar?.recipient == nil)
        try #require(try control("Copy for Agent").isEnabled)
        try checkUndisclosed()
    }

    fileprivate func changeToLeft() throws {
        let panel = try #require(self.panel)
        if !panel.expanded { try perform(.control("Show Draft")) }
        let menu = try destinationMenu()
        try #require(menu.items.dropFirst().first { $0.title == "Right pane" }?.state == .on)
        let left = try #require(menu.item(withTitle: "Left pane"))
        try #require(left.isEnabled)
        let stale = try #require(menu.item(withTitle: "Disconnect"))
        menu.performActionForItem(at: menu.index(of: left))
        menu.performActionForItem(at: menu.index(of: stale))
    }
}
