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
        let text = reader.window.textView
        #expect(!reader.window.isRestorable && !text.isEditable && text.isSelectable)
        #expect(text.enabledTextCheckingTypes == 0 && !text.usesFindPanel)
        #expect(reader.window.title == "Kept Visible Text")
        #expect(text.accessibilityLabel() == "Kept visible text")
        #expect(reader.window.firstResponder === text)
        #expect(!reader.window.hasTextSelection)
        let before = reader.board.changeCount
        text.copy(nil)
        #expect(reader.board.changeCount == before)
        text.setSelectedRange(NSRange(location: 2, length: 4))
        #expect(reader.window.hasTextSelection)
        text.copy(nil)
        #expect(reader.log.events.map(\.action) == [.readerCopy, .readerCopy])
        #expect(reader.log.events.map(\.outcome) == [.noSelection, .writeAccepted])
        let copied = try #require(reader.board.string(forType: .string))
        #expect(Array(copied.utf8) == Array("e\u{301} 界".utf8))
    }

    @Test
    func retainedCommandsUseTheLocalDocumentWhileRecordingIsPaused() {
        let reader = KeptTextFixture("first middle last")
        defer { reader.close() }
        reader.log.isPaused = true
        let text = reader.window.textView
        text.selectedRanges = [
            NSValue(range: NSRange(location: 0, length: 5)),
            NSValue(range: NSRange(location: 13, length: 4)),
        ]
        text.copy(nil)
        #expect(reader.board.string(forType: .string) == "first\nlast")
        reader.window.searchField.stringValue = "middle"
        let next = NSMenuItem()
        next.tag = Int(NSFindPanelAction.next.rawValue)
        text.performFindPanelAction(next)
        #expect(reader.selection == NSRange(location: 6, length: 6))
        #expect(reader.log.events.isEmpty)
    }

    @Test
    func retainedFindWrapsInBothDirectionsWithoutSharingAQuery() throws {
        // With only two matches, swapping Next and Previous gives the same selection.
        let reader = KeptTextFixture("🐇 cat Cat cat cat", visible: false)
        let sibling = KeptTextFixture("separate", visible: false)
        defer {
            sibling.close()
            reader.close()
        }
        let host = try AppKitHost(window: reader.window)
        defer { host.close() }
        reader.window.searchField.stringValue = "cat"
        for location in [3, 11, 15] {
            reader.find(.next)
            #expect(reader.selection == NSRange(location: location, length: 3))
        }
        try host.button("Next").press()
        #expect(reader.selection == NSRange(location: 3, length: 3))
        try host.button("Previous").press()
        #expect(reader.selection == NSRange(location: 15, length: 3))
        reader.find(.previous)
        #expect(reader.selection == NSRange(location: 11, length: 3))
        #expect(sibling.window.searchField.stringValue.isEmpty)
        #expect(!sibling.window.hasTextSelection && sibling.log.events.isEmpty)
        #expect(reader.log.events.map(\.outcome) == Array(repeating: .found, count: 6))
    }

    @Test
    func retainedFindRespectsLiteralSelectionAndUnsuccessfulSearches() throws {
        let reader = KeptTextFixture(".* one .*")
        defer { reader.close() }
        reader.find(.next)
        try #require(reader.window.searchField.currentEditor() != nil)
        reader.window.textView.setSelectedRange(NSRange(location: 0, length: 2))
        reader.find(.setFindString)
        #expect(reader.window.searchField.stringValue == ".*")
        reader.find(.next)
        #expect(reader.selection == NSRange(location: 7, length: 2))
        #expect(reader.window.firstResponder === reader.window.textView)
        reader.window.searchField.stringValue = "absent"
        reader.find(.previous)
        #expect(reader.window.status.stringValue == "No matches")
        #expect(!reader.window.hasTextSelection)
        #expect(reader.log.events.map(\.outcome) == [.unavailable, .found, .noMatch])
    }

    @Test
    func retainedSearchFeedbackFitsAndAnnouncesAtMinimumWidth() throws {
        let reader = KeptTextFixture("kept")
        defer { reader.close() }
        let window = reader.window
        #expect(window.status.isHidden)
        window.setContentSize(window.contentMinSize)
        let content = try #require(window.contentView)
        window.searchField.stringValue = String(repeating: "missing", count: 100)
        reader.find(.next)
        content.layoutSubtreeIfNeeded()
        #expect(!window.status.isHidden)
        #expect(window.searchField.cell?.accessibilityLabel() == "Find in kept text")
        try expectSearchTargets(in: window.searchField)
        try expectButtonTarget(window.previousButton)
        try expectButtonTarget(window.nextButton)
        try expectFindFeedbackFits(window.status, in: content)
        try expectFeedbackContrast(window.status)
        reader.recorder.expectMessages(["No matches"], in: window)
        window.searchField.stringValue = "kept"
        reader.find(.next)
        #expect(window.status.isHidden)
    }

    @Test
    func retainedTextCanScrollToTheLastMatch() throws {
        let text = String(repeating: "one two three\n", count: 400) + "last"
        let reader = KeptTextFixture(text)
        defer { reader.close() }
        let view = reader.window.textView
        let scroll = try #require(view.enclosingScrollView)
        reader.window.contentView?.layoutSubtreeIfNeeded()
        reader.window.searchField.stringValue = "last"
        reader.find(.next)
        #expect(reader.selection == NSRange(location: text.utf16.count - 4, length: 4))
        #expect(scroll.documentVisibleRect.minY > 0)
        #expect(view.string == text)
    }

    @Test
    func retainedFindReturnsKeyboardFocusToTheDocument() throws {
        let reader = KeptTextFixture("one two", visible: false)
        defer { reader.close() }
        let host = try AppKitHost(window: reader.window)
        defer { host.close() }
        let document = try host.byRole(.textArea, name: "Kept visible text").exactlyOne()
        let search = try host.searchField("Find in kept text")
        reader.find(.showFindPanel)
        let editor = try #require(reader.window.searchField.currentEditor() as? NSTextView)
        try #require(try search.isFocused)
        #expect(editor.enabledTextCheckingTypes == 0 && !editor.usesFindPanel)
        #expect(reader.window.searchField.recentsAutosaveName == nil)
        try host.typePrintableASCII("two")
        try host.pressKey(.return)
        #expect(reader.selection == NSRange(location: 4, length: 3))
        #expect(try document.isFocused, "Return should focus the matched document")
        reader.find(.showFindPanel)
        try #require(try search.isFocused)
        try host.pressKey(.escape)
        #expect(try document.isFocused, "Escape should restore document focus")
        #expect(reader.log.events.map(\.action) == [.readerFind])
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

    init(_ text: String, visible: Bool = true, title: String = "Kept Visible Text") {
        defaults = AppFixture.isolatedDefaults(suiteName: suite)
        log = TerminalRuntimeLog(defaults: defaults)
        window = TerminalReadingWindow(
            text: text, log: log, pasteboard: board, title: title, announce: recorder.record)
        if visible { window.makeKeyAndOrderFront(nil) }
    }

    var selection: NSRange { window.textView.selectedRange() }

    func find(_ action: NSFindPanelAction) {
        let item = NSMenuItem()
        item.tag = Int(action.rawValue)
        window.find(item)
    }

    func close() {
        window.close()
        board.releaseGlobally()
        defaults.removePersistentDomain(forName: suite)
    }
}
