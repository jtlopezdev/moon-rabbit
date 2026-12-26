// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Only the OSC 133 options needed to distinguish valid prompt boundaries.
/// Unknown extensions are inert. A malformed known option invalidates the marker.
struct LiveParserPrompt {
    let action: Substring
    private(set) var kind: Substring = "i"

    init?(_ text: String) {
        let fields = text.split(separator: ";", omittingEmptySubsequences: false)
        guard let first = fields.first, first.utf8.count == 1 else { return nil }
        action = first
        for field in fields.dropFirst() {
            guard let separator = field.firstIndex(of: "=") else { continue }
            let value = field[field.index(after: separator)...]
            guard accept(field[..<separator], value) else { return nil }
        }
    }

    private mutating func accept(_ key: Substring, _ value: Substring) -> Bool {
        switch key {
        case "k":
            kind = value
            return ["i", "s", "c", "r"].contains(value)
        case "cl": return ["line", "m", "v", "w"].contains(value)
        case "click_events": return ["0", "1", "2"].contains(value)
        case "special_key": return ["0", "1"].contains(value)
        default: return true
        }
    }

    var startsLine: Bool {
        action == "L" || ((action == "A" || action == "N") && kind != "r")
    }
}

/// One open prompt, without retaining command text or a navigation index.
/// Match a repaint by its row, counting full-page departures even without scrollback.
struct LivePromptGroup: Sendable {
    private var origin: UInt64?
    private var reusable = false

    mutating func submitted() { reusable = false }

    mutating func opens(_ marker: LiveParserPrompt, at row: UInt64) -> Bool {
        switch marker.action {
        case "A", "N": return begin(marker, at: row)
        case "P" where marker.kind == "i": origin = row
        case "B", "I": reusable = true
        case "C", "D": submitted()
        default: break
        }
        return false
    }

    private mutating func begin(_ marker: LiveParserPrompt, at row: UInt64) -> Bool {
        guard marker.kind != "r" else { return false }
        let reuse = marker.kind == "s" ? origin != nil : reusable && origin == row
        reusable = true
        guard marker.kind != "c", marker.action == "N" || !reuse else { return false }
        origin = row
        return marker.action == "A"
    }
}
