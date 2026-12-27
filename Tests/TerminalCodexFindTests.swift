// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func findingAnAssertionInACheckRetainsTheQuotedRunAndVisibleContext() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.checkSummary()
        let visit = try #require(pair.panel?.visit)
        let reader = try #require(visit.reader)
        let assertion = "    self.assertEqual(next_delay(2, 25), 25)"
        let failure = "AssertionError: 7 != 25"
        try pair.app.findInResult(failure, in: reader, window: pair.window)
        try captureReview(pair.window, name: "found-row")
        try #require(visit.selectedView === reader.textView && visit.hasNext)
        #expect(reader.textView.accessibilitySelectedText() == failure)
        try pair.verifyResultLabel(reader.textView)
        _ = try visibleText(failure, in: reader.textView)
        _ = try visibleText(assertion, in: reader.textView)
        try pair.app.pressSelectionButton("Ask", in: pair.window)
        let next = try #require(pair.app.delegate.readers.drafts.last?.sharing)
        #expect(next.excerpt.text == failure && !next.prompt.contains("self.assert"))
        try pair.showOriginal()
        try captureReview(pair.window, name: "source-return")
        let restored = try #require(pair.panel?.visit?.selectedView)
        #expect(restored.accessibilitySelectedText() == failure)
        try pair.verifyResultLabel(restored)
        _ = try visibleText(assertion, in: restored)
        try pair.press("Done")
        try await pair.verifyInput()
    }

    @Test
    func aMissingResultSearchNeverLeavesAPreviousLineSelected() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.checkSummary()
        let visit = try #require(pair.panel?.visit)
        let reader = try #require(visit.reader)
        let requests = pair.requests
        try pair.app.findInResult("missing row", in: reader, window: pair.window)
        try captureReview(pair.window, name: "missing-row")
        #expect(reader.textView.selectedRange().length == 0)
        #expect(!reader.status.isHiddenOrHasHiddenAncestor && reader.status.window === pair.window)
        #expect(reader.status.stringValue == "No matches")
        #expect(reader.nextButton.accessibilityLabel() == "Find next")
        #expect(reader.previousButton.accessibilityLabel() == "Find previous")
        #expect(reader.searchField.cell?.accessibilityLabel() == "Find in result")
        try #require(visit.hasNext && pair.requests == requests)
        let edit = try #require(reader.searchField.currentEditor() as? NSTextView)
        try pair.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: edit)
        try #require(visit.search.isHidden && visit.selectedView === reader.textView)
        _ = try await pair.inspect(
            "Next", name: "Run 1", line: 8, item: "c2", text: "    return min(45, delay)")
        try pair.press("Done")
        try await pair.verifyInput()
    }
}

extension CodexPairFixture {
    func verifyResultLabel(_ text: KeptTextView) throws {
        let visit = try #require(panel?.visit)
        let picker = try #require(visit.sourcePicker)
        #expect(visit.search.isHidden)
        #expect(picker.title == "Run 1 · Exit 1 · Line 9")
        #expect(picker.accessibilityValue() as? String == picker.title)
        #expect(text.accessibilityLabel() == "Run 1 · exit 1 · line 9")
    }

    func checkSummary() async throws {
        try await pair()
        let draft = try ask()
        let turn = try #require(try CodexReply.recorded("repeatedFailure").first)
        let answer = """
            Run 1 \u{60}FAILED (failures=1)\u{60}
            Run 1 \u{60}return min(45, delay)\u{60}

            The rate-limit test returned 7 seconds instead of 25.
            """
        try reply(1, turn.executions, answer)
        try await paste(draft, "Which test regressed?")
        try await submit()
        _ = try await inspect(
            "Check", name: "Run 1", line: 14, item: "c1", text: "FAILED (failures=1)")
    }
}

extension AppFixture {
    func findInResult(_ term: String, in reader: TerminalReading, window: NSWindow) throws {
        try press("f", keyCode: UInt16(kVK_ANSI_F), in: window)
        let editor = try #require(reader.searchField.currentEditor() as? NSTextView)
        editor.insertText(term, replacementRange: editor.selectedRange())
        try type("\r", keyCode: UInt16(kVK_Return), in: editor)
        window.layoutIfNeeded()
    }
}
