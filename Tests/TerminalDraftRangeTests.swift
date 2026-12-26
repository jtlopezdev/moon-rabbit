// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    private static let claim = "testDenied failed. Expected 403, received 401."

    @Test(arguments: [false, true])
    func checkingTwoRangesKeepsBothEndsAndTheLiveClaimVisible(reverse: Bool) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let suite = LongDraft.suite
        let fixture = SelectionFixture(plan: try suite.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let draft = try await askAboutLog(suite, in: split)
        let bytes = try await submitKeyboardReview(draft, in: split)
        let id = draft.excerpt.id
        let reply =
            "\(Self.claim)\r\n(\(id):16-18). 9 tests ran (\(id):27).\r\n(\(id):13-27) (\(id):16-17)"
        try await rerunLog(suite, reply: reply, in: split)
        let order = reverse ? ["27", "16-18", "27", "16-17"] : ["16-18", "27", "16-18"]
        for (index, lines) in order.enumerated() {
            try await checkRange(lines, in: split, name: "suite-\(reverse)-\(index)", draft: draft)
            try await verifyPastedBytes(bytes, at: split.bytes)
        }
        try await checkLargeRange(reverse ? id : id + ":13-27", draft, split)
        try await verifyPastedBytes(bytes, at: split.bytes)
        split.human.terminal.sendText("xx\r")
        try await waitFor("the unfinished command after checking each link") {
            split.human.terminal.string.contains("\npending-xx")
        }
        #expect(split.fixture.board.changeCount == split.changes)
    }

    private func checkRange(
        _ suffix: String, in split: SharingSplit, name: String,
        draft: TerminalSelectionSharing
    ) async throws {
        let pane = split.recipient.terminal
        let reader = try #require(draft.reader)
        let token = "\(draft.excerpt.id):\(suffix)"
        let expected = try #require(draft.excerpt.resolve(token))
        let rect = try visibleText(token, in: pane)
        try clickCitation(in: split, at: NSPoint(x: rect.midX, y: rect.midY))
        try #require(split.window.firstResponder === reader.textView)
        try #require(reader.textView.selectedRange() == expected.range)
        split.window.contentView?.layoutSubtreeIfNeeded()
        try assertVisibleGlyphs(expected.range, in: reader.textView)
        await drainTerminalCallbacks()
        try captureReview(split.window, name: name)
        try #require(reader.textView.selectedRange() == expected.range)
        try assertVisibleGlyphs(expected.range, in: reader.textView)
        _ = try visibleText(Self.claim, in: pane)
        _ = try visibleText(token, in: pane)
        try split.fixture.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: reader.textView)
        try #require(split.window.firstResponder === split.human.terminal)
    }

    private func checkLargeRange(
        _ token: String, _ draft: TerminalSelectionSharing, _ split: SharingSplit
    ) async throws {
        let pane = split.recipient.terminal
        let reader = try #require(draft.reader)
        let address = try #require(draft.excerpt.resolve(token))
        try #require(split.window.makeFirstResponder(pane))
        pane.setSelectedRange((pane.string as NSString).range(of: token))
        let action = address.lines == nil ? "Show excerpt" : "Show lines 13–27"
        try split.fixture.app.pressSelectionButton(action, in: split.window)
        await drainTerminalCallbacks()
        let text = reader.textView
        try #require(text.selectedRange() == address.range)
        let scroll = try #require(text.enclosingScrollView)
        try captureReview(split.window, name: address.lines == nil ? "suite-whole" : "suite-long")
        let first = try text.fullGlyph(at: address.range.location)
        #expect(scroll.documentVisibleRect.contains(first))
        text.scrollToEndOfDocument(nil)
        await drainTerminalCallbacks()
        let end = try text.fullGlyph(at: NSMaxRange(address.range) - 1)
        #expect(scroll.documentVisibleRect.contains(end))
        #expect(text.selectedRange() == address.range)
        try split.fixture.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: text)
        try #require(split.window.firstResponder === pane)
        try #require(split.window.makeFirstResponder(split.human.terminal))
    }

}

extension TerminalWindowTests {
    func visibleText(_ string: String, in text: NSTextView) throws -> NSRect {
        let range = (text.string as NSString).range(of: string)
        try #require(range.location != NSNotFound)
        return try assertVisibleGlyphs(range, in: text)
    }

    @discardableResult
    func assertVisibleGlyphs(_ range: NSRange, in text: NSTextView) throws -> NSRect {
        let window = try #require(text.window)
        var visible = NSRect.null
        for index in [range.location, NSMaxRange(range) - 1] {
            let glyph = NSRange(location: index, length: 1)
            let rect: NSRect
            if text.enclosingScrollView != nil {
                rect = try text.fullGlyph(at: index)
            } else {
                let screen = text.firstRect(forCharacterRange: glyph, actualRange: nil)
                rect = text.convert(window.convertFromScreen(screen), from: nil)
            }
            try #require(!rect.isEmpty)
            let clip = text.enclosingScrollView?.documentVisibleRect ?? text.bounds
            let frame = clip.intersection(text.visibleRect)
            #expect(frame.contains(rect), "Glyph \(index) at \(rect), viewport \(frame)")
            visible = visible.union(rect)
        }
        return visible
    }
}

extension NSTextView {
    // A text input client's candidate rectangle can already be clipped.
    // Ask TextKit for the full typographic segment in document coordinates.
    func fullGlyph(at offset: Int) throws -> CGRect {
        let manager = try #require(textLayoutManager)
        let start = manager.documentRange.location
        let first = try #require(manager.location(start, offsetBy: offset))
        let end = try #require(manager.location(first, offsetBy: 1))
        let range = try #require(NSTextRange(location: first, end: end))
        var rect = CGRect.null
        manager.enumerateTextSegments(in: range, type: .standard, options: [.rangeNotRequired]) {
            _, frame, _, _ in
            rect = rect.union(frame)
            return true
        }
        try #require(!rect.isEmpty)
        return rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }
}
