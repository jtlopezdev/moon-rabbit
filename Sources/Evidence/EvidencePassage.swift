// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Names are for people. A source keeps its receipt and opaque ID
/// even when two jobs print byte-identical lines.
@MainActor
struct EvidencePassage {
    let run: EvidenceReceipt?
    let source: EvidenceSource?
    let row: EvidenceRow?
    let output: String
    let name: String
    let occurrence: Int?

    init(selection: String, row: EvidenceRow? = nil) {
        name = EvidenceQuote.selection
        source = nil
        run = nil
        occurrence = nil
        self.row = row
        output = selection
    }

    init(
        run: EvidenceReceipt, result: EvidenceResult, source: EvidenceSource,
        row: EvidenceRow? = nil
    ) {
        self.run = run
        self.source = source
        name = run.name
        self.row = row
        output = source.output
        let prefix = source.menuPrefix
        let matches = result.sources.filter { $0.menuPrefix == prefix }
        occurrence =
            matches.count > 1
            ? matches.firstIndex(where: { $0.id == source.id }).map { $0 + 1 } : nil
    }

    var sourceTitle: String {
        guard let source else { return name }
        guard let command = source.command else { return "\(name) · \(source.label)" }
        return "\(name) · Exit \(command.exit)"
    }

    var title: String {
        guard let row else { return sourceTitle }
        return "\(sourceTitle) · Line \(row.number)"
    }

    var menuName: String {
        guard let source else { return title }
        let prefix = occurrence.map { "Occurrence \($0) · " } ?? ""
        guard source.command != nil else { return prefix + title }
        let label = String(source.label.map { $0.isWhitespace ? " " : $0 })
        return "\(prefix)\(title) · \(label)"
    }

    var details: String? {
        guard let source, let command = source.command else { return nil }
        return "\(source.label)\n\nFolder\n\(command.directory)\n\nExit \(command.exit)"
    }

    /// Match context changes only the local scroll position. A find result
    /// and Show in Check should have as much context as a quoted row.
    func reveal(_ range: NSRange, in text: KeptTextView) -> String {
        text.setSelectedRange(range)
        text.scrollRangeToVisible(range)
        let excerpt = SharedExcerpt(id: "local", text: output)
        guard let location = excerpt.resolve(excerpt.citation(for: range)) else {
            return sourceTitle
        }
        text.completeVisibleContext(excerpt.nearbyPassages(for: location) + [range])
        return sourceTitle + " · " + location.description.capitalized
    }
}

extension EvidenceSource {
    // Newlines fold into spaces in the menu. Keep the full label but mark
    // similar beginnings before the system can truncate their distinguishing tails.
    fileprivate var menuPrefix: String {
        label.prefix(36).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
