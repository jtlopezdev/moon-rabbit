// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func retainedWindowKeepsExactTextAndCopiesOnlyItsSelection() throws {
        let reader = KeptTextFixture("a e\u{301} 界")
        defer { reader.close() }
        let host = try AppKitHost(window: reader.window)
        defer { host.close() }
        let text = reader.window.reading.textView
        #expect(!reader.window.isRestorable && !text.isEditable && text.isSelectable)
        #expect(text.enabledTextCheckingTypes == 0 && !text.usesFindPanel)
        #expect(reader.window.title == "Kept Visible Text")
        #expect(text.accessibilityLabel() == "Kept visible text")
        #expect(reader.window.firstResponder === text)
        let document = try host.textArea("Kept visible text")
        #expect(try document.isFocused)
        #expect(!reader.window.reading.hasTextSelection)
        let before = HostedPasteboardState(reader.board)
        text.copy(nil)
        #expect(HostedPasteboardState(reader.board) == before)
        text.setSelectedRange(NSRange(location: 2, length: 4))
        #expect(reader.window.reading.hasTextSelection)
        text.copy(nil)
        #expect(reader.log.events.map(\.action) == [.readerCopy, .readerCopy])
        #expect(reader.log.events.map(\.outcome) == [.noSelection, .writeAccepted])
        let copied = try #require(reader.board.string(forType: .string))
        #expect(Array(copied.utf8) == Array("e\u{301} 界".utf8))
    }

    @Test
    func retainedCommandsUseTheLocalDocumentWhileRecordingIsPaused() throws {
        let reader = KeptTextFixture("first middle last")
        defer { reader.close() }
        let host = try AppKitHost(window: reader.window)
        defer { host.close() }
        reader.log.isPaused = true
        // A reader can own menu commands without being a restorable terminal.
        let focused = TerminalWindowSelection(key: reader.window, main: nil, ordered: [])
        #expect(focused.frontCommandWindow(in: []) === reader.window)
        #expect(focused.frontController(in: []) == nil)
        let text = reader.window.reading.textView
        text.selectedRanges = [
            NSValue(range: NSRange(location: 0, length: 5)),
            NSValue(range: NSRange(location: 13, length: 4)),
        ]
        text.copy(nil)
        #expect(reader.board.string(forType: .string) == "first\nlast")
        reader.window.reading.searchField.stringValue = "middle"
        let next = NSMenuItem()
        next.tag = Int(NSFindPanelAction.next.rawValue)
        text.performFindPanelAction(next)
        #expect(reader.selection == NSRange(location: 6, length: 6))
        #expect(reader.log.events.isEmpty)
        #expect(try host.textArea("Kept visible text").textSelection.text == "middle")
    }

    @Test
    func retainedFindWrapsInBothDirectionsWithoutSharingAQuery() throws {
        // With only two matches, swapping Next and Previous gives the same selection.
        let prefix = "🐇 cat Cat cat\n" + String(repeating: "one two three\n", count: 400)
        let last = prefix.utf16.count
        let reader = KeptTextFixture(prefix + "cat")
        let sibling = KeptTextFixture("separate")
        defer { reader.close() }
        defer { sibling.close() }
        let host = try AppKitHost(window: reader.window)
        defer { host.close() }
        reader.window.contentView?.layoutSubtreeIfNeeded()
        reader.window.reading.searchField.stringValue = "cat"
        for location in [3, 11, last] {
            reader.find(.next)
            #expect(reader.selection == NSRange(location: location, length: 3))
        }
        try expectLastMatchVisible(in: reader, host: host, text: prefix + "cat")
        try host.button("Next").press()
        #expect(reader.selection == NSRange(location: 3, length: 3))
        try host.button("Previous").press()
        #expect(reader.selection == NSRange(location: last, length: 3))
        reader.find(.previous)
        #expect(reader.selection == NSRange(location: 11, length: 3))
        #expect(sibling.window.reading.searchField.stringValue.isEmpty)
        #expect(!sibling.window.reading.hasTextSelection && sibling.log.events.isEmpty)
        #expect(reader.log.events.map(\.outcome) == Array(repeating: .found, count: 6))
    }

    @Test
    func retainedFindRespectsLiteralSelectionAndUnsuccessfulSearches() throws {
        let reader = KeptTextFixture(".* one .*")
        defer { reader.close() }
        let host = try AppKitHost(window: reader.window)
        defer { host.close() }
        reader.find(.next)
        try #require(reader.window.reading.searchField.currentEditor() != nil)
        try #require(try host.searchField("Find in kept text").isFocused)
        reader.window.reading.textView.setSelectedRange(NSRange(location: 0, length: 2))
        reader.find(.setFindString)
        #expect(reader.window.reading.searchField.stringValue == ".*")
        reader.find(.next)
        #expect(reader.selection == NSRange(location: 7, length: 2))
        #expect(reader.window.firstResponder === reader.window.reading.textView)
        reader.window.reading.searchField.stringValue = "absent"
        reader.find(.previous)
        #expect(reader.window.reading.status.stringValue == "No matches")
        #expect(!reader.window.reading.hasTextSelection)
        #expect(reader.log.events.map(\.outcome) == [.unavailable, .found, .noMatch])
    }

    @Test
    func retainedSearchFeedbackFitsAndAnnouncesAtMinimumWidth() throws {
        let reader = KeptTextFixture("kept")
        defer { reader.close() }
        let host = try AppKitHost(window: reader.window)
        defer { host.close() }
        let window = reader.window
        #expect(window.reading.status.isHidden)
        try host.resize(to: window.contentMinSize)
        let content = try #require(window.contentView)
        window.reading.searchField.stringValue = String(repeating: "missing", count: 100)
        reader.find(.next)
        content.layoutSubtreeIfNeeded()
        #expect(!window.reading.status.isHidden)
        #expect(window.reading.searchField.cell?.accessibilityLabel() == "Find in kept text")
        try expectSearchTargets(in: window.reading.searchField)
        try expectButtonTarget(window.reading.previousButton)
        try expectButtonTarget(window.reading.nextButton)
        try expectFindFeedbackFits(window.reading.status, in: content)
        try expectFeedbackContrast(window.reading.status)
        try reader.recorder.expectMessages(["No matches"], in: host)
        window.reading.searchField.stringValue = "kept"
        reader.find(.next)
        #expect(window.reading.status.isHidden)
    }

    private func expectLastMatchVisible(
        in reader: KeptTextFixture, host: AppKitHost, text: String
    ) throws {
        let view = reader.window.reading.textView
        let scroll = try #require(view.enclosingScrollView)
        #expect(scroll.documentVisibleRect.minY > 0)
        #expect(view.string == text)
        #expect(try host.textArea("Kept visible text").textSelection.text == "cat")
    }
}

@MainActor
struct KeptTextFixture {
    let suite = UUID().uuidString
    let defaults: UserDefaults
    let log: TerminalRuntimeLog
    let board = NSPasteboard.withUniqueName()
    let window: TerminalReadingWindow
    let recorder = AnnouncementRecorder()

    init(_ text: String, title: String = "Kept Visible Text") {
        self.init { _ in .kept(text, title: title) }
    }

    init(sharing text: String, rejectCopy: Bool = false) {
        self.init { board in
            let draft = TerminalSelectionSharing(
                excerpt: SharedExcerpt(id: "MR12345678", text: text),
                showSource: { false },
                copy: { value in
                    guard !rejectCopy else { return false }
                    board.clearContents()
                    return board.setString(value, forType: .string)
                })
            return .shared(draft)
        }
    }

    private init(content: (NSPasteboard) -> TerminalReading.Content) {
        defaults = AppFixture.isolatedDefaults(suiteName: suite)
        log = TerminalRuntimeLog(defaults: defaults)
        log.isPaused = false
        let reading = TerminalReading(
            content(board), log: log, pasteboard: board, announce: recorder.record)
        window = TerminalReadingWindow(reading)
    }

    var selection: NSRange { window.reading.textView.selectedRange() }

    func find(_ action: NSFindPanelAction) {
        let item = NSMenuItem()
        item.tag = Int(action.rawValue)
        window.reading.find(item)
    }

    func close() {
        window.close()
        board.releaseGlobally()
        defaults.removePersistentDomain(forName: suite)
    }
}
