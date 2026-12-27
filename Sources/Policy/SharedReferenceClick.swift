// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A Command-click is local to one word. Only consult a second bounded
/// word for the two printed forms below. An unfinished range never navigates.
enum SharedReferenceClick: Equatable {
    case single(String)
    case pair(chosen: String, other: String)
    case incomplete(id: String)

    enum Neighbor { case previous, next, previousRow }

    /// An unsuccessful press may protect focus even after a reading closes.
    /// Its identifier alone is never sufficient to navigate to a range.
    var id: String {
        switch self {
        case .incomplete(let id): return id
        case .single(let word), .pair(let word, _):
            return String(SharedCitation.proseToken(word).prefix { $0 != ":" })
        }
    }

    static func neighbor(for word: String) -> Neighbor? {
        if word.hasPrefix("(MR") && word.hasSuffix(",") && !word.hasSuffix("),") {
            return .next
        }
        if word.hasPrefix("MR") && (word.hasSuffix(")") || word.hasSuffix(").")) {
            return .previous
        }
        if word.wholeMatch(of: #/[0-9]{1,7}\)?\.?/#) != nil { return .previousRow }
        return nil
    }

    static func target(_ word: String, beside adjacent: String?) -> Self? {
        if let neighbor = neighbor(for: word) {
            let other = adjacent ?? ""
            switch neighbor {
            case .previousRow: return unfinished(other)
            case .next, .previous:
                let first = neighbor == .next
                return pair(
                    first: first ? word : other, last: first ? other : word, chooseFirst: first)
            }
        }
        if let start = unfinished(word) { return start }
        guard SharedCitation.proseToken(word).hasPrefix("MR") else { return nil }
        return .single(word)
    }

    private static func unfinished(_ word: String) -> Self? {
        guard let match = word.wholeMatch(of: #/\(?(MR[A-F0-9]{8}):[0-9]{1,7}-/#)
        else { return nil }
        return .incomplete(id: String(match.1))
    }

    private static func pair(first: String, last: String, chooseFirst: Bool) -> Self? {
        // Both addresses must stand alone. Never expand a shorthand such as
        // "(MR…:12, 30-32)" against the first ID or the current draft.
        let left = first.wholeMatch(of: #/\((MR[A-F0-9]{8}:[0-9]+(?:[-–][0-9]+)?),/#)
        let right = last.wholeMatch(of: #/(MR[A-F0-9]{8}:[0-9]+(?:[-–][0-9]+)?)\)\.?/#)
        let chosen = chooseFirst ? left?.1 : right?.1
        let other = chooseFirst ? right?.1 : left?.1
        guard let chosen else { return nil }
        guard let other else { return .incomplete(id: String(chosen.prefix(10))) }
        return .pair(chosen: String(chosen), other: String(other))
    }
}
