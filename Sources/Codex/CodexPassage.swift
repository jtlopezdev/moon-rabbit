// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Names are for people. A command keeps its reviewed turn and item ID
/// even when two jobs print byte-identical lines.
struct CodexPassage {
    let grant: CodexGrant?
    let command: CodexExecution?
    let row: CodexRow?
    let output: String
    let name: String
    let occurrence: Int?

    init(selection: String, row: CodexRow? = nil) {
        name = CodexQuote.selection
        command = nil
        grant = nil
        occurrence = nil
        self.row = row
        output = selection
    }

    init(result: CodexResult, command: CodexExecution, row: CodexRow? = nil) {
        grant = result.grant
        self.command = command
        name = result.grant.name
        self.row = row
        output = command.output
        let prefix = command.menuPrefix
        let matches = result.executions.filter { $0.menuPrefix == prefix }
        occurrence = matches.count > 1 ? matches.firstIndex(of: command).map { $0 + 1 } : nil
    }

    var sourceTitle: String {
        guard let command else { return name }
        return "\(name) · Exit \(command.exit)"
    }

    var title: String {
        guard let row else { return sourceTitle }
        return "\(sourceTitle) · Line \(row.number)"
    }

    var menuName: String {
        guard let command else { return title }
        let prefix = occurrence.map { "Occurrence \($0) · " } ?? ""
        let label = String(command.command.map { $0.isWhitespace ? " " : $0 })
        return "\(prefix)\(title) · \(label)"
    }

    var details: String? {
        guard let grant, let command else { return nil }
        return "\(command.command)\n\nFolder\n\(grant.binding.directory)\n\nExit \(command.exit)"
    }

    /// Match context changes only the local scroll position. A find result
    /// and Show in Check should have as much context as a quoted row.
    @MainActor func reveal(_ range: NSRange, in text: KeptTextView) -> String {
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

extension CodexExecution {
    // Newlines fold into spaces in the menu. Keep the full label but mark
    // similar beginnings before the system can truncate their distinguishing tails.
    fileprivate var menuPrefix: String {
        command.prefix(36).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
