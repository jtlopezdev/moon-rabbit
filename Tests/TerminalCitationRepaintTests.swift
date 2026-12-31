// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension PrismSession {
    func receiveFrames(_ updates: String...) {
        for update in updates { dataReceived(slice: Array(update.utf8)[...]) }
    }

    func captureSelection(ifEstablished established: Bool) throws -> TerminalSelectionEvidence? {
        guard established else { return nil }
        let evidence = try #require(selectionEvidence())
        return evidence
    }

    fileprivate func repaintCitation(_ update: String, checking token: String?) async throws {
        let original = try captureSelection(ifEstablished: token != nil)
        try await presentUpdate(update)
        if let original {
            try #require(!original.isCurrent && !original.reveal())
            try #require(terminal.accessibilitySelectedText() == token)
        }
    }

    // Deliver a complete update while a real child waits. Test both the
    // pending and painted states without making timing depend on a sleep.
    func presentUpdate(_ update: String) async throws {
        receiveFrames(update)
        try #require(liveRevision != terminal.displayedRevision)
        try await eventually(self.liveRevision, equals: self.terminal.displayedRevision)
    }
}

extension TerminalWindowTests {
    enum CitationSpelling: CaseIterable {
        case enDash, split, cursor

        func frame(_ id: String) -> (token: String, status: String, update: String) {
            switch self {
            case .enDash: ("(\(id):1–2).", "Waiting", "\rWorking")
            case .split: ("\(id):1-\n  2", "Working 45s", "\rWorking 46s")
            case .cursor: ("\(id):1-2", "Working", "\u{1b}[?25l")
            }
        }
    }

    @Test(arguments: CitationSpelling.allCases)
    func explicitCitationSurvivesRepaintAndCopiesVerbatim(_ spelling: CitationSpelling) async throws
    {
        let (fixture, session, view, reader, id) = try await SelectionFixture().shareSelection()
        let (token, status, update) = spelling.frame(id)
        let early = spelling == .split ? try view.citationButton() : nil
        let screen = token.replacingOccurrences(of: "\n", with: "\r\n")
        try await session.presentUpdate("\r\n\(screen)\r\n\(status)")
        if let early {
            view.selectOccurrence("\(id):1-")
            try #require(early.title == "Ask")
        }
        view.selectOccurrence(token)
        let button = try early ?? view.citationButton()
        try #require(button.title == "Show lines 1–2")
        try await session.repaintCitation(update, checking: spelling == .cursor ? token : nil)
        view.copy(nil)
        try #require(fixture.board.string(forType: .string) == token)
        try #require(button.accessibilityPerformPress())
        #expect(reader.textView.accessibilitySelectedText() == reader.textView.string)
        #expect(reader.sharing?.reference.title == "\(id):1-2")
        #expect(reader.status.stringValue == "Showing lines 1–2")
        #expect(view.window?.firstResponder === reader.textView)
        #expect(session.process.sendCount == 0)
    }

    @Test
    func aRepaintCannotSubstituteAnotherValidCitationOrReviveTheOldOne() async throws {
        let (fixture, session, view, reader, id) = try await SelectionFixture().shareSelection()
        let app = fixture.app.delegate
        try await session.presentUpdate("\r\n\(id):2")
        let range = (view.string as NSString).range(of: "\(id):2")
        view.setSelectedRange(range)
        let offer = try #require(TerminalCitation(in: app, view: view))
        try await session.presentUpdate("\r\(id):1")
        try #require(!offer.follow(in: app))
        try #require(!session.selectionIsActive && view.window?.firstResponder === view)
        let button = try view.citationButton()
        try #require(button.isHidden && !button.accessibilityPerformPress())
        try await session.presentUpdate("\r\(id):2")
        view.setSelectedRange(range)
        try #require(!offer.follow(in: app))
        try #require(!reader.hasTextSelection && app.readers.drafts == [reader])
        try #require(button.accessibilityPerformPress())
        #expect(reader.textView.accessibilitySelectedText() == "retry later")
    }

    @Test
    func anOrdinarySelectionStillClearsOnLiveChanges() async throws {
        let (fixture, session) = try await SelectionFixture().select()
        let reader = try fixture.shareAndResume()
        let view = session.terminal
        let token = "MR12NOTHEX:2"
        try await session.presentUpdate("\r\n\(token)\r\nWorking 1s")
        view.selectOccurrence(token)
        let button = try view.citationButton()
        try #require(button.title == "Ask")
        try await session.presentUpdate("\rWorking 2s")
        #expect(!session.selectionIsActive && button.isHidden)
        #expect(fixture.app.delegate.readers.drafts == [reader])
    }
}

extension PrismTerminalView {
    func citationButton(sourceLocation: SourceLocation = #_sourceLocation) throws -> NSButton {
        try #require((window as? TerminalWindow)?.titlebar.ask, sourceLocation: sourceLocation)
    }
}
