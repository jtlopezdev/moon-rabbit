// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Source labels direct navigation only within the supplied review. They do
/// not identify a pairing, confer access or name a terminal session.
struct CodexQuote: Hashable, Sendable {
    static let selection = "Your lines"
    let source: String
    let text: String

    static func citations(
        in answer: String, authorized names: [String], withoutCommands excerpt: SharedExcerpt? = nil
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
            let cited = quote.directed(to: excerpt, answering: names.last, suffix: parts[2])
            guard seen.insert(Data((cited.source + "\n" + cited.text).utf8)).inserted
            else { continue }
            result.append(cited)
            if result.count == 16 { return result }
        }
        return result
    }

    // Codex also prints a standalone heading above consecutive quotes.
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

    // An answer with no commands can explicitly quote the approved input
    // under its own turn name. Require the exact printed single-line address
    // and literal text. A bare run name or an earlier turn cannot redirect it.
    private func directed(to excerpt: SharedExcerpt?, answering name: String?, suffix: String)
        -> Self
    {
        guard let excerpt, source == name,
            let cited = excerpt.resolve(SharedCitation.proseToken(suffix)),
            let lines = cited.lines, lines.lowerBound == lines.upperBound,
            let range = Range(cited.range, in: excerpt.text),
            excerpt.text[range].utf8.elementsEqual(text.utf8)
        else { return self }
        return Self(source: Self.selection, text: text)
    }

    private static func source(for prefix: String, in names: [String]) -> String? {
        var heading = prefix.trimmingCharacters(in: CharacterSet(charactersIn: " -*:\t—"))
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
    func occurrences(in output: String) -> [CodexRow] {
        var matches = [CodexRow]()
        var start = 0
        let wanted = text.trimmingCharacters(in: .whitespaces)
        for (offset, row) in output.components(separatedBy: "\n").enumerated() {
            let count = row.utf16.count
            if row.trimmingCharacters(in: .whitespaces).utf8.elementsEqual(wanted.utf8) {
                matches.append(
                    CodexRow(number: offset + 1, range: NSRange(location: start, length: count)))
            }
            start += count + 1
        }
        return matches
    }
}

struct CodexRow: Equatable, Sendable {
    let number: Int
    let range: NSRange
}

struct CodexMatch: Equatable, Sendable {
    let command: CodexExecution
    let row: CodexRow
}

extension CodexResult {
    func matches(_ quote: CodexQuote) throws -> [CodexMatch] {
        guard quote.source == grant.name else { throw CodexIssue.mismatch }
        var matches = [CodexMatch]()
        for command in executions {
            for row in quote.occurrences(in: command.output) {
                guard matches.count < 16 else { throw CodexIssue.limit }
                matches.append(CodexMatch(command: command, row: row))
            }
        }
        return matches
    }
}
