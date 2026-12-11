// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

struct TerminalPaneChoice: Equatable {
    let id: UUID
    let title: String
    let folder: String?
    let position: String?
    let status: TerminalTabIndicator?
    let canReveal: Bool
    let question: String?

    static func filter(_ panes: [Self], query: String) -> [Self] {
        let terms = query.split(whereSeparator: \.isWhitespace)
        return panes.filter { $0.matches(terms) }.sorted { $0.rank < $1.rank }
    }

    static func selection(in panes: [Self], keeping id: UUID?) -> Int? {
        panes.firstIndex { $0.id == id }
            ?? panes.firstIndex(where: \.canReveal) ?? panes.indices.first
    }

    private var rank: Int {
        switch status {
        case .needsInput: 0
        case .resultReady: 1
        case nil: 2
        }
    }

    private func matches(_ terms: [Substring]) -> Bool {
        let fields = [title, folder, position, status?.label].compactMap { $0 }
        return terms.allSatisfy { term in
            fields.contains {
                $0.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }
}
