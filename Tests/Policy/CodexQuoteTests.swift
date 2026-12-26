// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MoonRabbit

struct CodexQuoteTests {
    private let names = ["Run 1", "Run 2", "Run 3"]
    private let tick = "\u{60}"

    private func claim(_ heading: String, _ text: String) -> String {
        "\(heading) \(tick)\(text)\(tick)"
    }

    private func read(_ lines: [String]) -> [CodexQuote] {
        CodexQuote.citations(in: lines.joined(separator: "\n"), authorized: names)
    }

    @Test
    func repeatQuotesWithDifferentReviewedRunsHaveDifferentSourcesInAnswerOrder() {
        let replay = claim("- Run 3:", "AssertionError: 7 != 25")
        let earlier = claim("**Run 1 (failure)**", "AssertionError: 7 != 25")
        let lines = [
            replay, claim("Run 2", "OK") + " — all four passed.", earlier,
            claim("Run 1 (return)", "    return min(45, delay)"), replay,
            claim("Your lines", "Retry-After: 25"),
        ]
        let quotes = read(lines)
        #expect(quotes.map(\.source) == ["Run 3", "Run 2", "Run 1", "Run 1", "Your lines"])
        #expect(
            quotes.map(\.text) == [
                "AssertionError: 7 != 25", "OK", "AssertionError: 7 != 25",
                "    return min(45, delay)", "Retry-After: 25",
            ])
    }

    @Test
    func missingOrAmbiguousSourceNamesDoNotGrantAuthority() {
        for heading in [
            "", "run 2", "run1", "Run 21", "Run 1 (2)", "Run 1 (Run 3)", "Run 3 ()",
            "Run 4", "line 3", "(Run 1)", "From Run 2", "Run 1 (𝕣)", "Run 1 (two words)",
        ] {
            #expect(read([claim(heading, "OK")]).isEmpty, "\(heading)")
        }
        let a = claim("Run 1", "First")
        let b = claim("Run 2", "Second")
        #expect(read([a + ", " + b, "Run 2 " + tick + "dangling", tick, "OK"]).isEmpty)
        #expect(read(["Run 1: OK", claim("Run 3", "\t "), claim("Run 1", "")]).isEmpty)
    }

    @Test
    func onlyAnEntireLiteralPrintedLineCanMatch() {
        let output = "🐇\nNOT OK\nOK?\n☁️\n  OK\t\nOK\n"
        let quote = CodexQuote(source: "Run 3", text: "OK")
        let matches = quote.occurrences(in: output)
        #expect(matches.map(\.number) == [5, 6])
        #expect(matches.map { (output as NSString).substring(with: $0.range) } == ["  OK\t", "OK"])
        #expect(quote.occurrences(in: "ok\nOk\nOK now").isEmpty)
        let accent = CodexQuote(source: "Run 2", text: "é")
        #expect(accent.occurrences(in: "e\u{301}").isEmpty)
        #expect(read([claim("Run 2", "é"), claim("Run 2", "e\u{301}")]).count == 2)
    }

    @Test
    func boundedQuotesAndDescriptiveQualifiersIncludeTheLastLegalByte() {
        let word = String(repeating: "a", count: 24)
        let text = String(repeating: "🐇", count: 256)
        #expect(read([claim("Run 2 (\(word))", text)]).first?.text == text)
        #expect(read([claim("Run 2 (\(word)z)", text)]).isEmpty)
        #expect(read([claim("Run 2", text + "!")]).isEmpty)
        let quotes = read((1...24).map { claim("Run 3", String($0)) })
        #expect(quotes.count == 16)
        #expect(quotes.last?.text == "16")
    }

    @Test
    func aHeadingAppliesOnlyToTheBareQuotesImmediatelyUnderIt() {
        let ok = tick + "OK" + tick
        let error = tick + "Error" + tick
        let grouped = read(["Run 1", "", ok, error, "Unknown", error, "Run 2", error])
        #expect(grouped.map(\.source) == ["Run 1", "Run 1", "Run 2"])
        #expect(grouped.map(\.text) == ["OK", "Error", "Error"])
        for broken in ["another run", " " + ok, ok + " later", "Run 9", ok + error] {
            #expect(read(["Run 1", broken, ok]).isEmpty)
        }
        #expect(read(["Run 1", claim("Run 2", "B"), ok]).map(\.source) == ["Run 2"])
    }

    @Test
    func aQuoteOfTheApprovedInputNeedsItsExactAddressAndTheAnsweringTurn() {
        let selection = SharedExcerpt(id: "MRABCDEF12", text: "AssertionError: 7 != 25\nOK")
        let row = "AssertionError: 7 != 25"
        func source(_ name: String, _ text: String, _ suffix: String) -> String? {
            CodexQuote.citations(
                in: claim(name, text) + " " + suffix, authorized: names, withoutCommands: selection
            ).first?.source
        }
        #expect(source("Run 3", row, "(MRABCDEF12:1)") == "Your lines")
        #expect(source("Run 3", "OK", "[MRABCDEF12:2]") == "Your lines")
        #expect(source("Run 1", row, "[MRABCDEF12:1]") == "Run 1")
        #expect(source("Run 3", "OK", "[MRABCDEF12:1]") == "Run 3")
        for suffix in ["", "MRABCDEF12", "MRABCDEF12:1-2", "MR00000000:1", "MRABCDEF12:2"] {
            #expect(source("Run 3", row, suffix) == "Run 3")
        }
        #expect(read([claim("Run 3", row) + " MRABCDEF12:1"]).first?.source == "Run 3")
    }
}
