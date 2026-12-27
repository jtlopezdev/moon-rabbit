// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [false, true], [false, true])
    func nativeServicesReceivesTheSameTextAsCopy(soft: Bool, literal: Bool) throws {
        let view = PrismTerminalView(frame: CGRect(x: 0, y: 0, width: 340, height: 180))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        view.clipboard = board
        let part = literal ? "A\u{2028}�" : "e\u{301}界"
        let rest = literal ? "\u{2029}B" : "another row"
        let text = part + (soft ? "" : "\n") + rest
        let lines = ["PRIVATE_" + part, rest + "_AFTER"]
        view.show(
            lines.map { $0.map { PrismViewCell(text: String($0)) } },
            cursor: nil, joins: [false, soft])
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
    func servicesPreserveStylesAcrossALayoutBreak() throws {
        let view = PrismTerminalView(frame: CGRect(x: 0, y: 0, width: 340, height: 180))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        view.show(
            [[PrismViewCell(text: "a")], [PrismViewCell(text: "b", underline: true)]],
            cursor: nil, joins: [false, true])
        view.setSelectedRange(NSRange(location: 0, length: 3))
        try checkServiceExport(view, to: board, text: "ab")
        board.declareTypes([.rtf], owner: nil)
        try #require(view.writeSelection(to: board, type: .rtf))
        let data = try #require(board.data(forType: .rtf))
        let styled = try #require(NSAttributedString(rtf: data, documentAttributes: nil))
        try #require(styled.string == "ab")
        #expect(styled.attribute(.underlineStyle, at: 1, effectiveRange: nil) as? Int == 1)
    }

    @Test
    func aLayoutBreakAloneAndAnUnknownTypeDoNotReplaceTheServicePasteboard() throws {
        let view = PrismTerminalView(frame: CGRect(x: 0, y: 0, width: 340, height: 180))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        view.show(
            [[PrismViewCell(text: "a")], [PrismViewCell(text: "b")]],
            cursor: nil, joins: [false, true])
        view.setSelectedRange(NSRange(location: 1, length: 1))
        try #require(board.setString("untouched", forType: .string))
        let before = board.changeCount
        #expect(!view.writeSelection(to: board, types: view.writablePasteboardTypes))
        #expect(!view.writeSelection(to: board, type: .string))
        view.setSelectedRange(NSRange(location: 0, length: 1))
        #expect(!view.writeSelection(to: board, types: [.fileURL]))
        #expect(!view.writeSelection(to: board, type: .fileURL))
        #expect(board.changeCount == before && board.string(forType: .string) == "untouched")
    }

    @Test
    func equalPaintCannotKeepAnOfferAcrossAChangedLiteral() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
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
