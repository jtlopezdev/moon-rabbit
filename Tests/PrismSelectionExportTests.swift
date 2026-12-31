// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [false, true], [false, true])
    func nativeServicesReceivesTheSameTextAsCopy(soft: Bool, literal: Bool) throws {
        let view = PrismTerminalView(340, 180)
        let board = privatePasteboard()
        view.clipboard = board
        let part = literal ? "A\u{2028}�" : "e\u{301}界"
        let rest = literal ? "\u{2029}B" : "another row"
        let text = part + (soft ? "" : "\n") + rest
        view.showRows("PRIVATE_" + part, rest + "_AFTER", joins: [false, soft])
        let range = NSRange(location: 8, length: text.utf16.count)
        view.setAccessibilitySelectedTextRange(range)
        try #require(view.accessibilitySelectedText()?.utf8.elementsEqual(text.utf8) == true)
        view.copy(nil)
        try #require(board.string(forType: .string)?.utf8.elementsEqual(text.utf8) == true)
        try checkServiceExport(view, to: board, text: text)
        #expect(view.accessibilitySelectedTextRange() == range)
    }

    private func checkServiceExport(
        _ view: PrismTerminalView, to board: NSPasteboard, text: String
    ) throws {
        let types = view.writablePasteboardTypes
        board.clearContents()
        try #require(view.writeSelection(to: board, types: types))
        let plain = try #require(board.string(forType: .string))
        #expect(Array(plain.utf8) == Array(text.utf8))
        let rich = board.availableType(from: [.rtf, .string]) == .rtf
        if rich { try checkRichText(board, text: text) }
        let range = view.accessibilitySelectedTextRange()
        #expect((view.accessibilityRTF(for: range) != nil) == rich)
        board.clearContents()
        try #require(board.setString("untouched", forType: .string))
        let count = board.changeCount
        #expect(view.writeSelection(to: board, types: [.rtf]) == rich)
        if rich {
            try checkRichText(board, text: text)
        } else {
            #expect(board.changeCount == count)
            #expect(board.string(forType: .string) == "untouched")
        }
        board.declareTypes([.string], owner: nil)
        try #require(view.writeSelection(to: board, type: .string))
        #expect(board.string(forType: .string)?.utf8.elementsEqual(text.utf8) == true)
    }

    private func checkRichText(_ board: NSPasteboard, text: String) throws {
        let data = try #require(board.data(forType: .rtf))
        let styled = try #require(NSAttributedString(rtf: data, documentAttributes: nil))
        #expect(Array(styled.string.utf8) == Array(text.utf8))
    }

    @Test
    func servicesExportStyledTextButNotTheLayoutBreakOrUnsupportedTypes() throws {
        let view = PrismTerminalView(340, 180)
        let board = privatePasteboard()
        view.show(
            [[prismCell("a")], [prismCell("b", underline: true)]],
            cursor: nil, joins: [false, true])
        try checkRejectedServiceWrites(view, to: board)
        view.select(0..<3)
        try checkServiceExport(view, to: board, text: "ab")
        board.declareTypes([.rtf], owner: nil)
        try #require(view.writeSelection(to: board, type: .rtf))
        let data = try #require(board.data(forType: .rtf))
        let styled = try #require(NSAttributedString(rtf: data, documentAttributes: nil))
        try #require(styled.string == "ab")
        #expect(styled.attribute(.underlineStyle, at: 1, effectiveRange: nil) as? Int == 1)
    }

    private func checkRejectedServiceWrites(_ view: PrismTerminalView, to board: NSPasteboard)
        throws
    {
        view.select(1..<2)
        try #require(board.setString("untouched", forType: .string))
        let before = board.changeCount
        #expect(!view.writeSelection(to: board, types: view.writablePasteboardTypes))
        #expect(!view.writeSelection(to: board, type: .string))
        #expect(board.changeCount == before && board.string(forType: .string) == "untouched")
        view.select(0..<1)
        #expect(!view.writeSelection(to: board, types: [.fileURL]))
        #expect(!view.writeSelection(to: board, type: .fileURL))
        #expect(board.changeCount == before && board.string(forType: .string) == "untouched")
    }

    @Test
    func equalPaintCannotKeepAnOfferAcrossAChangedLiteral() async throws {
        let fixture = SelectionFixture().scoped()
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        let view = session.terminal
        let app = fixture.app.delegate
        let passage = "\(id):2\u{2028}"
        let span = NSRange(location: 0, length: passage.utf16.count)
        try await session.presentUpdate("\u{1b}[2J\u{1b}[H\(passage)")
        view.setSelectedRange(span)
        let offer = try #require(TerminalCitation(in: app, view: view))
        try #require(view.accessibilitySelectedText() == passage)
        let display = view.string
        try await session.presentUpdate("\r\(id):2\u{2029}")
        #expect(view.string == display && !session.selectionIsActive)
        try await session.presentUpdate("\r\(passage)")
        view.setSelectedRange(span)
        #expect(!offer.follow(in: app))
        #expect(!reader.hasTextSelection && view.window?.firstResponder === view)
        #expect(session.process.sendCount == 0)
    }
}

extension TerminalWindowTests {
    @Test
    func livePrismCopyRecordsTheExitedDocumentAndRejectsClose() async throws {
        let board = privatePasteboard()
        let defaults = privateDefaults().defaults
        let activity = TerminalCopyActivity(defaults: defaults, pasteboard: board)
        activity.isPaused = false
        let probe = ShellProbe(makeSession: {
            startupSession($0, copyActivity: activity)
        })
        defer { probe.session.close() }
        let view = try #require(probe.session.view as? PrismTerminalView)
        try #require(view.clipboard === board)
        probe.session.runShell("printf ABC")
        try await probe.waitForEnd()
        view.select(0..<3)
        let copy = NSMenuItem(
            title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        try #require(view.validateUserInterfaceItem(copy))
        #expect(activity.runtime.events.isEmpty)
        view.copy(copy)
        #expect(board.data(forType: .string) == Data("ABC".utf8))
        #expect(activity.count(.writeAccepted) == 1)
        probe.session.close()
        try checkClosedPrismCopy(view, item: copy, activity: activity)
    }

    private func checkClosedPrismCopy(
        _ view: PrismTerminalView, item: NSMenuItem, activity: TerminalCopyActivity
    ) throws {
        let board = activity.pasteboard
        board.clearContents()
        try #require(board.setString("sentinel", forType: .string))
        let before = board.changeCount
        #expect(view.selectedPlainText == "ABC")
        #expect(!view.validateUserInterfaceItem(item))
        view.copy(item)
        #expect(board.changeCount == before && board.string(forType: .string) == "sentinel")
        #expect(activity.count(.writeAccepted) == 1 && activity.count(.noSelection) == 1)
        #expect(activity.runtime.events.map(\.action) == [.copy, .copy])
        #expect(activity.runtime.events.map(\.outcome) == [.writeAccepted, .staleTarget])
        activity.isPaused = true
        view.copy(item)
        #expect(board.changeCount == before && activity.runtime.events.count == 2)
    }

    @Test
    func livePrismCopyRejectsAClosedDocumentWithoutARecorder() {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        let board = privatePasteboard()
        let view = session.terminal
        view.clipboard = board
        view.showRows("X")
        view.selectAll(nil)
        session.close()
        let before = board.changeCount
        view.copy(nil)
        #expect(board.changeCount == before)
    }

    @Test
    func livePrismPasteRequiresTextAndRechecksTheFocusedTargetAtDispatch() throws {
        let view = PrismTerminalView(frame: TerminalWindow.defaultContentRect)
        let board = privatePasteboard()
        view.clipboard = board
        let paste = NSMenuItem(
            title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        #expect(!view.validateUserInterfaceItem(paste))
        var values = [String]()
        view.onPaste = { values.append($0) }
        #expect(!view.validateUserInterfaceItem(paste))
        try #require(board.setString("input", forType: .string))
        #expect(view.validateUserInterfaceItem(paste))
        #expect(view.validateMenuItem(paste))
        let window = try focusedPrismWindow(for: view)
        try #require(view.validateMenuItem(paste))
        try #require(window.makeFirstResponder(nil))
        view.paste(paste)
        #expect(values.isEmpty)
        #expect(!view.validateUserInterfaceItem(paste))
        try #require(window.makeFirstResponder(view))
        view.paste(paste)
        #expect(values == ["input"])
        view.onPaste = nil
        #expect(!view.validateUserInterfaceItem(paste))
    }
}
