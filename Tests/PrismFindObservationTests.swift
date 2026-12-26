// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MoonRabbit

struct PrismFindObservationTests {
    typealias Row = PrismFindDocument.Row

    @Test
    func onlyTheSameViewportCanAdvanceAnOccurrence() throws {
        let row: Row = ("one one", 2, false, false)
        let document = PrismFindDocument(rows: [row], first: 0, height: 1)
        let settings = TerminalFindOptions()
        let hit = try #require(
            try document.find("one", settings: settings, forward: true, after: nil))
        let position = PrismFindPosition(hit, in: document, text: "one", settings: settings)
        let next = PrismFindRequest(
            text: "one", settings: settings, forward: true, previous: position)
        #expect(nextOffset(next, in: document) == 4)
        let older: Row = ("past", 5, false, false)
        let rebased = PrismFindDocument(rows: [older, row], first: 1, height: 1)
        #expect(nextOffset(next, in: rebased) == 4)
        for other: Row in [
            ("one two", 2, false, false), ("one one", 3, false, false),
            ("one one", 2, true, false), ("one one", 2, false, true),
        ] {
            let changed = PrismFindDocument(rows: [other], first: 0, height: 1)
            #expect(nextOffset(next, in: changed) == 0)
        }
        let alternate = PrismFindDocument(rows: [row], first: 0, height: 1, alternate: true)
        #expect(nextOffset(next, in: alternate) == 0)
        #expect(position.occurrence(in: document, text: "ONE", settings: settings) == nil)
        #expect(position.occurrence(in: document, text: "one", settings: .init(regex: true)) == nil)
    }

    @Test
    func navigationUsesTheDestinationAndLiteralBytesAfterAWrappedMatch() throws {
        let rows: [Row] = [("é", 1, false, false), ("界", 0, true, true), ("a", 1, false, false)]
        let page = PrismFindDocument(rows: rows, first: 1, height: 2)
        let settings = TerminalFindOptions()
        let hit = try #require(
            try page.find("é界", settings: settings, forward: true, after: nil))
        let position = PrismFindPosition(hit, in: page, text: "é界", settings: settings)
        let destination = PrismFindDocument(rows: rows, first: 0, height: 2)
        #expect(
            position.occurrence(in: destination, text: "é界", settings: settings) == hit.occurrence)
        #expect(position.occurrence(in: destination, text: "e\u{301}界", settings: settings) == nil)
        #expect(position.occurrence(in: page, text: "é界", settings: settings) == nil)
        var edited = rows
        edited[0].text = "e\u{301}"
        let replacement = PrismFindDocument(rows: edited, first: 0, height: 2)
        #expect(position.occurrence(in: replacement, text: "é界", settings: settings) == nil)
    }

    private func nextOffset(_ request: PrismFindRequest, in document: PrismFindDocument) -> Int? {
        guard case .found(let position) = request.search(in: document) else { return nil }
        return position.hit.selection.location
    }
}
