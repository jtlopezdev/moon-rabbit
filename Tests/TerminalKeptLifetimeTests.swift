// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func keptQuestionSamplesTheTextAtDispatchAndLeavesFindAlone() async throws {
        try await withEvidenceSplit { split in
            try await split.displayEvidence("one\r\ntwo\r\nthree", until: "three")
            let kept = try split.keepOutput()
            defer { kept.close() }
            let item = try #require(split.fixture.edit.item(withTitle: "Ask About Selection…"))
            try split.verifyUnavailableAsk(item)
            _ = try kept.choosePassage("one")
            try #require(split.app.delegate.validateMenuItem(item))
            kept.reading.searchField.selectText(nil)
            try split.verifyUnavailableAsk(item)
            _ = try kept.choosePassage("two")
            try #require(split.app.delegate.validateMenuItem(item))
            try split.checkSourceCommands()
            try split.checkNewSelectionAtDispatch(kept, item: item)
        }
    }

    @Test
    func closingKeepNeverRevealsALiveSubstitute() async throws {
        try await withEvidenceSplit { split in
            let kept = try split.keepOutput()
            _ = try kept.choosePassage("ready")
            let draft = try split.askFromKeep(kept)
            let item = try split.keptAction("Show in Kept Text", draft: draft)
            kept.close()
            let menu = try #require(item.menu)
            menu.performActionForItem(at: menu.index(of: item))
            let reader = try #require(draft.reader)
            #expect(reader.status.stringValue == "Original unavailable. Showing saved text.")
            #expect(reader.textView.string == "ready" && !kept.isVisible)
            #expect(!split.human.hasTextSelection && !split.recipient.hasTextSelection)
            #expect(split.app.delegate.readers.windows.isEmpty)
            try split.checkUndisclosed()
        }
    }

    @Test
    func aKeptReadingCannotTargetAnotherTabAfterItsTabCloses() async throws {
        try await withEvidenceSplit { split in
            let kept = try split.keepOutput()
            defer { kept.close() }
            _ = try kept.choosePassage("ready")
            let item = try #require(split.fixture.edit.item(withTitle: "Ask About Selection…"))
            try #require(split.app.delegate.validateMenuItem(item))
            let other = try split.otherReadingHost(keeping: kept)
            split.window.close()
            await drainTerminalCallbacks()
            try #require(other.isVisible && other.sharingSidebar == nil)
            try split.verifyUnavailableAsk(item)
            #expect(kept.isVisible && kept.reading.searchField.stringValue == "ready")
            kept.reading.textView.copy(nil)
            #expect(split.fixture.board.string(forType: .string) == "ready")
        }
    }

    @Test
    func aKeptQuestionRetiresTheOpenInsertion() async throws {
        let split = try await pairedSplit()
        let kept = try split.keepOutput("Keep Selection")
        defer { kept.close() }
        _ = try kept.choosePassage("retry later")
        split.keyForCommands(split.window)
        let older = try split.ask()
        let oldButton = try split.review()
        split.keyForCommands(kept)
        let newer = try split.askFromKeep(kept)
        try #require(newer.excerpt.text == "retry later")
        #expect(older.lastQueued == nil && older.question.stringValue == "Why?")
        try #require(split.panel?.approval == nil)
        try split.perform(.click(oldButton), .expect(.undisclosed))
        await drainTerminalCallbacks()
        try split.checkUndisclosed()
        #expect(
            newer.lastQueued == nil
                && split.window.firstResponder === newer.question.currentEditor())
    }
}

extension SharingSplit {
    fileprivate func verifyUnavailableAsk(_ item: NSMenuItem) throws {
        let app = self.app.delegate
        try #require(!app.validateMenuItem(item))
        let before = app.readers.drafts.count
        app.askAboutSelection(item)
        try #require(app.readers.drafts.count == before)
        try checkUndisclosed()
    }

    fileprivate func checkSourceCommands() throws {
        for name in ["Keep Visible Text", "Keep Selection", "Share Selection…", "Reveal Evidence"] {
            let item = try #require(fixture.edit.item(withTitle: name))
            #expect(!app.delegate.validateMenuItem(item))
        }
    }

    fileprivate func checkNewSelectionAtDispatch(_ kept: TerminalReadingWindow, item: NSMenuItem)
        throws
    {
        let view = kept.reading.textView
        let selection = (view.string as NSString).range(of: "three")
        view.setSelectedRange(selection)
        let app = self.app.delegate
        app.askAboutSelection(item)
        let reader = try #require(app.readers.drafts.last)
        #expect(reader.sharing?.excerpt.text == "three")
        #expect(view.selectedRange() == selection && kept.reading.searchField.stringValue == "two")
        reader.close()
        #expect(app.readers.windows == [kept] && app.readers.drafts.isEmpty)
        try #require(kept.isVisible)
        _ = try kept.choosePassage("one")
        #expect(view.string.contains("three"))
        try checkUndisclosed()
    }

    fileprivate func otherReadingHost(keeping kept: TerminalReadingWindow) throws -> TerminalWindow
    {
        let app = self.app.delegate
        app.newWindow(nil)
        let other = try #require(app.controllers.last?.terminalWindow)
        try #require(other !== window)
        app.windowSelection = { [weak kept, weak other] in
            TerminalWindowSelection(
                key: kept, main: other, ordered: [kept, other].compactMap { $0 })
        }
        return other
    }
}
