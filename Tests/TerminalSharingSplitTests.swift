// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below])
    func sharingBetweenLiveJobsRequiresOneExplicitPaste(direction: SplitDirection) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let split = try SharingSplit(
            fixture, home: home, direction: direction,
            job: sharedForegroundReader(SharingSplit.reader(in: home)))
        try await split.begin()
        let sends = split.human.process.sendCount
        let draft = try split.ask()
        let expected = try checkPreview(draft)
        try split.checkUndisclosed()
        try #require(split.human.process.sendCount == sends)
        try #require(try Data(contentsOf: split.input) == Data(SharingSplit.command.utf8))
        try await split.complete()
        try #require(try checkPreview(draft).utf8.elementsEqual(expected.utf8))
        try await insertReviewedPrompt(expected, into: split)
    }

    private func checkPreview(_ draft: TerminalSelectionSharing) throws -> String {
        let preview = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        let excerpt = SharedExcerpt(id: draft.excerpt.id, text: SharingSplit.selected)
        let expected = excerpt.prompt(question: "Why?")
        try #require(preview.string.utf8.elementsEqual(expected.utf8))
        try #require(draft.prompt.utf8.elementsEqual(expected.utf8))
        return expected
    }

    private func insertReviewedPrompt(_ prompt: String, into split: SharingSplit) async throws {
        let humanSends = split.human.process.sendCount
        try PaneClickFixture.click(split.recipient.view, padding: true)
        try #require(split.controller.focusedCommandSession === split.recipient)
        let menu = try split.fixture.insertionMenu()
        try #require(menu.items.first?.isEnabled == true)
        try split.checkUndisclosed()
        menu.performActionForItem(at: 0)
        try #require(split.recipient.process.sendCount == 1)
        try #require(split.human.process.sendCount == humanSends)
        let expected = Data("\u{1b}[200~\(prompt)\u{1b}[201~".utf8)
        try await verifyPastedBytes(expected, at: split.bytes)
        #expect(split.recipient.process.sendCount == 1)
        #expect(split.human.process.sendCount == humanSends)
        #expect(try Data(contentsOf: split.input) == Data((SharingSplit.command + "xx\r").utf8))
        #expect(split.fixture.board.changeCount == split.changes)
        #expect(split.fixture.activity.runtime.events.isEmpty)
    }
}
