// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func findAndAskReadTheOriginalUnicodeSeparators() async throws {
        try await withEvidenceSplit { split in
            let view = split.human.terminal
            let literal = "A🐇\u{2028}\u{2028}�\u{2029}"
            let query = literal + " B"
            let line = literal + "\u{1B}[8m\u{2028}\u{1B}[0mB"
            try await split.displayEvidence("prior\r\n\(line)\r\nlater", until: "later")
            split.findEvidence(query, forward: true)
            let range = view.accessibilitySelectedTextRange()
            #expect(view.accessibilityString(for: range) == query)
            #expect(view.accessibilityAttributedString(for: range)?.string == query)
            #expect(view.accessibilityValue()?.hasPrefix("prior\n\(query)\nlater") == true)
            #expect(
                split.human.captureReading(.viewport, byteLimit: 1024)
                    == .retained("prior\n\(query)\nlater"))
            try await split.checkFoundPassage(query, at: 6, prefix: "prior\nA🐇���� B")
        }
    }

    @Test(arguments: [false, true])
    func narrowingAnAlternatePageKeepsTheFoundRun(forward: Bool) async throws {
        try await withEvidenceSplit { split in
            let narrow = split.resizeEvidence(width: 924)
            try await checkWidePage(in: split, narrow: narrow, forward: forward)
            try await checkNarrowPage(in: split, columns: narrow, forward: forward)
        }
    }

    private func checkWidePage(in split: SharingSplit, narrow: Int, forward: Bool) async throws {
        let view = split.human.terminal
        let wide = split.resizeEvidence(width: 1220)
        try #require(wide > narrow + 8 && narrow > 34)
        let table =
            "\u{1B}[?1049h\u{1B}[HBuild log\u{1B}[\(wide - 6)GRUNNING"
            + "\u{1B}[2;1HID17  compile assets\u{1B}[2;\(narrow - 8)HID42  test"
        try await split.displayEvidence(table, until: "ID42  test")
        try #require(split.human.alternate && view.string.contains("RUNNING"))
        try #require(
            split.window.firstResponder === view && split.human.isActivePane?() == true)
        split.findEvidence("ID17", forward: forward)
        try #require(
            view.selectedRange() == NSRange(location: wide + 1, length: 4),
            "First responder \(split.window.firstResponder === view), displayed \(view.displayedRevision ?? 0), live \(split.human.liveRevision)"
        )
        try #require(view.selectedPlainText == "ID17")
        view.setSelectedRange(NSRange(location: 0, length: 0))
    }

    private func checkNarrowPage(in split: SharingSplit, columns: Int, forward: Bool) async throws {
        let view = split.human.terminal
        try #require(split.resizeEvidence(width: 924) == columns)
        try #require(!view.string.contains("RUNNING") && view.string.contains("ID42"))
        try #require(view.string.hasPrefix("Build log\nID17  compile assets"))
        split.findEvidence("ID17", forward: forward)
        try await split.checkFoundPassage("ID17", at: 10, prefix: "Build log\nID17")
        let draft = try #require(split.fixture.app.delegate.readers.drafts.last)
        draft.close()
        _ = split.resizeEvidence(width: 1220)
        #expect(view.string.contains("RUNNING"))
    }

}

extension SharingSplit {
    fileprivate func resizeEvidence(width: CGFloat) -> Int {
        window.setContentSize(NSSize(width: width, height: 512))
        window.contentView?.layoutSubtreeIfNeeded()
        return human.terminal.columns
    }

    func findEvidence(_ query: String, forward: Bool) {
        let view = human.terminal
        view.findPasteboard.clearContents()
        #expect(view.findPasteboard.setString(query, forType: .string))
        let item = NSMenuItem()
        item.tag = Int((forward ? NSFindPanelAction.next : .previous).rawValue)
        view.performFindPanelAction(item)
    }

    func checkFoundPassage(_ query: String, at location: Int, prefix: String)
        async throws
    {
        let view = human.terminal
        let range = NSRange(location: location, length: query.utf16.count)
        try checkUndisclosed()
        for pass in 0..<2 {
            if pass == 1 { await drainTerminalCallbacks() }
            #expect(view.string.hasPrefix(prefix))
            #expect(view.selectedRange() == range)
            #expect(view.accessibilitySelectedTextRange() == range)
            #expect(view.accessibilitySelectedText() == query)
            #expect(human.captureReading(.selection, byteLimit: 1024) == .retained(query))
            view.copy(nil)
            #expect(fixture.board.string(forType: .string) == query)
        }
        let service = NSPasteboard.withUniqueName()
        defer { service.releaseGlobally() }
        try #require(view.writeSelection(to: service, types: view.writablePasteboardTypes))
        #expect(service.string(forType: .string)?.utf8.elementsEqual(query.utf8) == true)
        try inspectKeptAndSharedPassage(query)
    }

    private func inspectKeptAndSharedPassage(_ query: String) throws {
        let readers = fixture.app.delegate.readers
        let count = fixture.board.changeCount
        try fixture.perform("Keep Selection")
        let kept = try #require(readers.windows.last)
        #expect(kept.reading.textView.string == query)
        kept.close()
        try #require(window.makeFirstResponder(human.terminal))
        try fixture.app.pressSelectionButton("Ask", in: window)
        let draft = try #require(readers.drafts.last?.sharing)
        #expect(draft.excerpt.text == query)
        #expect(fixture.board.changeCount == count)
        try #require(recipient.process.sendCount == 0)
    }
}
