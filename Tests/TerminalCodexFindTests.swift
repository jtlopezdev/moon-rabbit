// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    private static let summary = """
        Run 1 `FAILED (failures=1)`
        Run 1 `return min(45, delay)`

        The rate-limit test returned 7 seconds instead of 25.
        """

    @Test(arguments: [("AssertionError: 7 != 25", true), ("missing row", false)])
    func findInCheckedOutput(query: String, matches: Bool) async throws {
        let (pair, draft) = try await codexDraft()
        try await pair.turn(1, draft, "Which test regressed?", .failure(Self.summary))
        try await pair.inspect(
            .check, .run(1, "c1", 14, "FAILED (failures=1)", then: (true, 1)))
        let visit = try #require(pair.panel?.visit)
        let reader = try #require(visit.reader)
        let requests = pair.requests
        try pair.app.findInResult(query, in: reader, window: pair.window)
        try captureReview(pair.window, name: matches ? "found-row" : "missing-row")
        try #require(visit.hasNext && pair.requests == requests)
        if matches {
            try #require(visit.selectedView === reader.textView)
            try pair.verifyFoundRow(query, in: reader.textView)
            _ = try visibleText(query, in: reader.textView)
            let next = try pair.askSelection()
            #expect(next.excerpt.text == query && !next.prompt.contains("self.assert"))
            try pair.showOriginal()
            try captureReview(pair.window, name: "source-return")
            try pair.verifyFoundRow(query, in: #require(pair.panel?.visit?.selectedView))
        } else {
            try pair.dismissMissingResult(in: reader, visit: visit)
            try await pair.inspect(.next, .run(1, "c2", 8, "    return min(45, delay)"))
        }
        try await pair.finishCheck()
    }
}

extension CodexPairFixture {
    func verifyFoundRow(_ query: String, in text: KeptTextView) throws {
        #expect(text.accessibilitySelectedText() == query)
        let visit = try #require(panel?.visit)
        let picker = try #require(visit.sourcePicker)
        #expect(visit.search.isHidden)
        #expect(picker.title == "Run 1 · Exit 1 · Line 9")
        #expect(picker.accessibilityValue() as? String == picker.title)
        #expect(text.accessibilityLabel() == "Run 1 · exit 1 · line 9")
        _ = try visibleText("    self.assertEqual(next_delay(2, 25), 25)", in: text)
    }

    func dismissMissingResult(in reader: TerminalReading, visit: EvidenceVisit) throws {
        #expect(reader.textView.selectedRange().length == 0)
        #expect(!reader.status.isHiddenOrHasHiddenAncestor && reader.status.window === window)
        #expect(reader.status.stringValue == "No matches")
        #expect(reader.nextButton.accessibilityLabel() == "Find next")
        #expect(reader.previousButton.accessibilityLabel() == "Find previous")
        #expect(reader.searchField.cell?.accessibilityLabel() == "Find in result")
        let edit = try #require(reader.searchField.currentEditor() as? NSTextView)
        try app.type(.escape, in: edit)
        try #require(visit.search.isHidden && visit.selectedView === reader.textView)
    }
}

extension AppFixture {
    func findInResult(_ term: String, in reader: TerminalReading, window: NSWindow) throws {
        try press(.find, in: window)
        let editor = try #require(reader.searchField.currentEditor() as? NSTextView)
        editor.insertText(term, replacementRange: editor.selectedRange())
        try type(.enter, in: editor)
        window.layoutIfNeeded()
    }
}
