// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Source labels direct navigation only within the supplied review. They do
/// not identify a pairing, confer access or name a terminal session.
struct EvidenceQuote: Sendable {
    static let selection = "Your lines"
    let source: String
    let text: String
    private let citedInput: ClosedRange<Int>?

    init(source: String, text: String, citedInput: ClosedRange<Int>? = nil) {
        self.source = source
        self.text = text
        self.citedInput = citedInput
    }

    private var identity: Data {
        let span = citedInput.map { "\($0.lowerBound)-\($0.upperBound)" } ?? ""
        return Data((source + "\n" + span + "\n" + text).utf8)
    }

    static func citations(
        in answer: String, authorized names: [String], input: SharedExcerpt? = nil
    ) -> [Self] {
        let labels = names + [selection]
        var seen = Set<Data>()
        var result = [Self]()
        var heading: String?
        for line in answer.split(separator: "\n") {
            let parts = line.components(separatedBy: "`")
            guard let quote = parse(parts, labels: labels, heading: &heading),
                (1...1024).contains(quote.text.utf8.count),
                !quote.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { continue }
            let cited = quote.addressed(in: input, answering: names.last, suffix: parts[2])
            guard seen.insert(cited.identity).inserted else { continue }
            result.append(cited)
            if result.count == 16 { return result }
        }
        return result
    }

    // A reply can also use a standalone heading above consecutive quotes.
    // Only bare quotes inherit it. Any other line ends that group.
    private static func parse(_ parts: [String], labels: [String], heading: inout String?) -> Self?
    {
        guard parts.count == 3 else {
            heading = parts.count == 1 ? source(for: parts[0], in: labels) : nil
            return nil
        }
        if let heading, parts[0].isEmpty, parts[2].isEmpty {
            return Self(source: heading, text: parts[1])
        }
        heading = nil
        guard let name = source(for: parts[0], in: labels) else { return nil }
        return Self(source: name, text: parts[1])
    }

    // A reply can cite both the approved input and command output under
    // its own heading. Retain both candidates until the whole turn is read.
    private func addressed(in input: SharedExcerpt?, answering name: String?, suffix: String)
        -> Self
    {
        guard let input, source == name,
            let lines = input.resolve(SharedCitation.proseToken(suffix))?.lines
        else { return self }
        return Self(source: source, text: text, citedInput: lines)
    }

    func inputRows(in input: String) -> [EvidenceRow] {
        if source == Self.selection { return occurrences(in: input) }
        guard let citedInput else { return [] }
        return occurrences(in: input).filter { row in
            citedInput.contains(row.number)
                && (input as NSString).substring(with: row.range).utf8.elementsEqual(text.utf8)
        }
    }

    private static func source(for prefix: String, in names: [String]) -> String? {
        let label = prefix.trimmingCharacters(in: .whitespaces)
        // A foreground response used these two labels in place of parentheses.
        // Strip them only at the delimiter. Do not infer a command from either word.
        for suffix in [" failure —", " return —"] where label.hasSuffix(suffix) {
            let name = label.dropLast(suffix.count)
            return names.first { name.utf8.elementsEqual($0.utf8) }
        }
        return qualifiedSource(label, in: names)
    }

    private static func qualifiedSource(_ label: String, in names: [String]) -> String? {
        var heading = label.trimmingCharacters(in: CharacterSet(charactersIn: " -*:\t—"))
        // A real reply used “Run 1 (failure)” and “Run 1 (return)”.
        // Ignore one descriptive word, never a number or another run name.
        if heading.hasSuffix(")"), let start = heading.range(of: " (") {
            let word = heading[start.upperBound...].dropLast()
            guard (1...24).contains(word.utf8.count),
                word.allSatisfy({ $0.isASCII && $0.isLetter })
            else { return nil }
            heading = String(heading[..<start.lowerBound])
        }
        return names.first { heading.utf8.elementsEqual($0.utf8) }
    }

    /// Keep the entire original row, including indentation. A short result
    /// such as OK must never match part of another word.
    func occurrences(in output: String) -> [EvidenceRow] {
        var matches = [EvidenceRow]()
        var start = 0
        let wanted = text.trimmingCharacters(in: .whitespaces)
        for (offset, row) in output.components(separatedBy: "\n").enumerated() {
            let count = row.utf16.count
            if row.trimmingCharacters(in: .whitespaces).utf8.elementsEqual(wanted.utf8) {
                matches.append(
                    EvidenceRow(number: offset + 1, range: NSRange(location: start, length: count)))
            }
            start += count + 1
        }
        return matches
    }
}

struct EvidenceRow: Equatable, Sendable {
    let number: Int
    let range: NSRange
}

struct EvidenceMatch: Equatable, Sendable {
    let source: EvidenceSource
    let row: EvidenceRow
}

extension EvidenceResult {
    func matches(_ quote: EvidenceQuote, in run: String) throws -> [EvidenceMatch] {
        guard quote.source == run else { throw EvidenceIssue.mismatch }
        var matches = [EvidenceMatch]()
        for source in sources {
            for row in quote.occurrences(in: source.output) {
                guard matches.count < 16 else { throw EvidenceIssue.limit }
                matches.append(EvidenceMatch(source: source, row: row))
            }
        }
        return matches
    }
}
