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
        let matches = result.executions.filter { $0.command == command.command }
        occurrence = matches.count > 1 ? matches.firstIndex(of: command).map { $0 + 1 } : nil
    }

    var title: String {
        var text = name
        if let command { text += " · Exit \(command.exit)" }
        if let row { text += " · Line \(row.number)" }
        return text
    }

    var menuName: String {
        guard let command else { return title }
        let raw = command.command.replacingOccurrences(of: "\n", with: " ")
        let suffix = occurrence.map { " · Occurrence \($0)" } ?? ""
        return "\(title) · \(raw)\(suffix)"
    }

    var details: String? {
        guard let grant, let command else { return nil }
        return "\(command.command)\n\nFolder\n\(grant.binding.directory)\n\nExit \(command.exit)"
    }

    /// Selection is exact. Context affects only the local scroll position.
    @MainActor func reveal(in text: KeptTextView) {
        guard let row else { return }
        text.setSelectedRange(row.range)
        text.scrollRangeToVisible(row.range)
        let excerpt = SharedExcerpt(id: "local", text: output)
        if let citation = excerpt.resolve("local:\(row.number)") {
            text.completeVisibleContext(excerpt.nearbyPassages(for: citation) + [row.range])
        }
    }
}
