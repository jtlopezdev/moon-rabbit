// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MoonPrism
import Synchronization

@testable import MoonRabbit

/// Compare with a fresh complete enumeration, including both local offsets.
private final class SampledHistory: Sendable {
    let page: LiveSession
    let projections = Mutex(0)

    init(_ page: LiveSession) { self.page = page }

    var source: PrismFindSource {
        PrismFindSource(
            cells: (page.historyCount + page.rows) * page.columns, page: page,
            document: { [self] in
                projections.withLock { $0 += 1 }
                return document
            },
            commit: { _, _ in nil })
    }

    var document: PrismFindDocument {
        PrismFindDocument(
            rows: page.textRows(), first: page.historyCount - page.scrolledBack, height: page.rows,
            alternate: page.alternate)
    }
}

struct PrismFindRetryTests {
    private let limit = 12

    private func history(_ line: String = "FAIL one") throws -> LiveSession {
        let size = try #require(LiveSize(columns: 8, rows: 3))
        var page = LiveSession(size: size, historyLimit: limit)
        try #require(page.start() == true)
        let body = "a\r\nb\r\n" + line + "\r\nFAIL two" + String(repeating: "\r\nbusy", count: 9)
        _ = page.receive(Array(body.utf8)[...])
        return page
    }

    private func request(
        _ query: String = "FAIL", settings: TerminalFindOptions = .init(),
        forward: Bool = true, previous: PrismFindPosition? = nil
    ) -> PrismFindRequest {
        PrismFindRequest(text: query, settings: settings, forward: forward, previous: previous)
    }

    private func reusedMatch(_ query: PrismFindRequest, before: LiveSession, after: LiveSession)
        -> Bool
    {
        let first = SampledHistory(before).source
        let fresh = SampledHistory(after)
        let retry = query.retry(after: query.search(in: first), from: first)
        #expect(retry.retrying && !query.retrying)
        let outcome = retry.search(in: fresh.source)
        let expected = query.search(in: fresh.document)
        switch (outcome, expected) {
        case (.found(let actual), .found(let full)):
            #expect(actual.hit == full.hit)
            var moved = after
            moved.scroll(by: actual.hit.scroll)
            let selected = actual.occurrence(
                in: SampledHistory(moved).document, text: query.text, settings: query.settings)
            #expect(selected == full.hit.occurrence)
        case (.invalid, .invalid), (.missing, .missing): break
        default: Issue.record("Retried Find disagreed with a new full search")
        }
        return fresh.projections.withLock { $0 == 0 }
    }

    @Test(arguments: ["FAIL one", "👋fail", "e\u{301} FAIL", "1234567FAIL", "1234567界FAIL"])
    func prismRetainsMatchesThroughEviction(_ line: String) throws {
        let old = try history(line)
        var next = old
        // Fill the free space, then evict the two complete leading rows.
        let remaining = limit - old.historyCount
        for _ in 0...(remaining + 2) {
            #expect(reusedMatch(request(), before: old, after: next))
            _ = next.receive(Array("\r\nFAIL new".utf8)[...])
        }
        #expect(!reusedMatch(request(), before: old, after: next))
    }

    @Test
    func changingTheSearchStartOrMatchingRulesRequiresANewScan() throws {
        let old = try history()
        var next = old
        _ = next.receive(Array("\r\nFAIL new".utf8)[...])
        let result = request().search(in: SampledHistory(old).source)
        guard case .found(let first) = result else {
            Issue.record("The first occurrence was missing")
            return
        }
        for query in [
            request(forward: false), request(previous: first), request("one\nFAIL"),
            request(settings: .init(wholeWord: true)), request(settings: .init(regex: true)),
            request("[", settings: .init(regex: true)), request("new"),
        ] {
            #expect(!reusedMatch(query, before: old, after: next))
        }
        #expect(
            reusedMatch(request(settings: .init(caseSensitive: true)), before: old, after: next))
    }

    @Test
    func onlyAnEarlierHitOnTheSameLayoutCanBeReused() throws {
        let old = try history()
        var next = old
        next.scroll(by: next.historyCount)
        #expect(!reusedMatch(request(), before: old, after: next))
        #expect(!reusedMatch(request(), before: next, after: old))
        next = old
        _ = next.resize(try #require(LiveSize(columns: 10, rows: 3)))
        #expect(!reusedMatch(request(), before: old, after: next))
        next = old
        next.clearHistory()
        _ = next.receive(Array("\r\nFAIL new".utf8)[...])
        #expect(!reusedMatch(request(), before: old, after: next))
        next = old
        _ = next.receive(Array("\u{1b}[?1049hFAIL alt".utf8)[...])
        #expect(!reusedMatch(request(), before: old, after: next))
        let sibling = try history("pass")
        #expect(!reusedMatch(request(), before: old, after: sibling))
    }
}

extension PrismFindRetryTests {
    @Test
    func compareRetriedLiteralsAcrossWidthsWrapsAndEvictions() throws {
        let lines = [
            "aaa", "👣", "ABABABA", "XXX", "aß", "αβγ", "abcde界END", "cafe\u{301}",
            "abcdefX", "a\u{2028}b", "abcdef", "FAIL", "text", "again", ".", ".", "last",
        ]
        let literals = ["aa", "ABA", "SS", "α", "界END", "e", "\u{301}", "fX", "\u{2028}", "FAIL"]
        var reused = 0
        var rescanned = 0
        for width in 5...9 {
            let size = try #require(LiveSize(columns: width, rows: 3))
            var page = LiveSession(size: size, historyLimit: 15)
            try #require(page.start() == true)
            _ = page.receive(Array(lines.joined(separator: "\r\n").utf8)[...])
            var next = page
            for _ in 0...16 {
                for query in literals {
                    if reusedMatch(request(query), before: page, after: next) {
                        reused += 1
                    } else {
                        rescanned += 1
                    }
                }
                _ = next.receive(Array("\r\nFAIL".utf8)[...])
            }
        }
        #expect(reused > 0 && rescanned > 0)
    }
}

struct PrismFindObservationTests {
    typealias Row = PrismFindDocument.Row

    @Test
    func onlyTheSameViewportCanAdvanceAnOccurrence() throws {
        let row: Row = ("one one", 2, false, false)
        let document = PrismFindDocument(rows: [row], first: 0, height: 1)
        let settings = TerminalFindOptions()
        let hit = try document.requireHit("one", settings: settings)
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
        let hit = try page.requireHit("é界", settings: settings)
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
