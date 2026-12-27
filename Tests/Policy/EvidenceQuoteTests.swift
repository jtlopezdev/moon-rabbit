// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MoonRabbit

struct EvidenceQuoteTests {
    private let names = ["Run 1", "Run 2", "Run 3"]
    private let tick = "\u{60}"

    private func claim(_ heading: String, _ text: String) -> String {
        "\(heading) \(tick)\(text)\(tick)"
    }

    private func read(_ lines: [String]) -> [EvidenceQuote] {
        EvidenceQuote.citations(in: lines.joined(separator: "\n"), authorized: names)
    }

    @Test
    func equalRowsCannotSubstituteForAnItemOrItsOriginalMetadata() throws {
        let file = EvidenceSource(id: .init("café"), label: "a", output: "OK", command: nil)
        let other = EvidenceSource(id: .init("cafe\u{301}"), label: "a", output: "OK", command: nil)
        let command = EvidenceSource.Command(directory: "/tmp/café", exit: 0)
        let task = EvidenceSource(id: file.id, label: "a", output: "OK", command: command)
        #expect(file != other)
        #expect(file != task)
        #expect(command != EvidenceSource.Command(directory: "/tmp/cafe\u{301}", exit: 0))
        let result = EvidenceResult(answer: "OK", sources: [file, other])
        let hits = try result.matches(EvidenceQuote(source: "Run 1", text: "OK"), in: "Run 1")
        #expect(hits.map(\.source) == [file, other])
        #expect(result != EvidenceResult(answer: "OK", sources: [other, file]))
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
    func aDelimitedResultLabelStillRequiresOneWholeAuthorizedRunName() {
        let labels = ["Run 3 failure —", "Run 3 return —"]
        let records = read([claim(labels[0], "Error"), claim(labels[1], "return 0")])
        #expect(records.map(\.source) == ["Run 3", "Run 3"])
        #expect(records.map(\.text) == ["Error", "return 0"])
        for other in ["Run 4", "Run 3 or Run 2", "Run 31", "Run 3 —", "Run 3 failure"] {
            #expect(read([claim(other + " failure —", "Error")]).isEmpty)
        }
        #expect(read([claim("Run 1 return", "Error"), claim("Run 2 or —", "OK")]).isEmpty)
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
        let quote = EvidenceQuote(source: "Run 3", text: "OK")
        let matches = quote.occurrences(in: output)
        #expect(matches.map(\.number) == [5, 6])
        #expect(matches.map { (output as NSString).substring(with: $0.range) } == ["  OK\t", "OK"])
        #expect(quote.occurrences(in: "ok\nOk\nOK now").isEmpty)
        let accent = EvidenceQuote(source: "Run 2", text: "é")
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
        func matches(_ name: String, _ text: String, _ suffix: String) -> [Int] {
            let quote = EvidenceQuote.citations(
                in: claim(name, text) + " " + suffix, authorized: names, input: selection
            ).first
            return quote?.inputRows(in: selection.text).map(\.number) ?? []
        }
        #expect(matches("Run 3", row, "(MRABCDEF12:1)") == [1])
        #expect(matches("Run 3", "OK", "[MRABCDEF12:2]") == [2])
        #expect(matches("Run 3", "OK", "[MRABCDEF12:1-2]") == [2])
        #expect(matches("Run 1", row, "[MRABCDEF12:1]").isEmpty)
        #expect(matches("Run 3", "OK", "[MRABCDEF12:1]").isEmpty)
        #expect(matches("Run 3", " OK", "[MRABCDEF12:2]").isEmpty)
        #expect(matches("Your lines", "OK", "") == [2])
        for suffix in ["", "MRABCDEF12", "MRABCDEF12:1-3", "MR00000000:1", "MRABCDEF12:2"] {
            #expect(matches("Run 3", row, suffix).isEmpty)
        }
        #expect(read([claim("Run 3", row) + " MRABCDEF12:1"]).first?.source == "Run 3")
    }

    @Test
    func exactCitationsCanDistinguishTwoIdenticalRowsButARangeCanStillBeAmbiguous() {
        let excerpt = SharedExcerpt(id: "MRABCDEF12", text: "OK\nOther\nOK")
        let ok = claim("Run 3", "OK")
        let claims = ["1", "3", "3", "1-3"].map { ok + " [MRABCDEF12:\($0)]" }
        let quotes = EvidenceQuote.citations(
            in: claims.joined(separator: "\n"), authorized: names, input: excerpt)
        #expect(quotes.map { $0.inputRows(in: excerpt.text).map(\.number) } == [[1], [3], [1, 3]])
        #expect(quotes.allSatisfy { $0.source == "Run 3" })
    }
}
