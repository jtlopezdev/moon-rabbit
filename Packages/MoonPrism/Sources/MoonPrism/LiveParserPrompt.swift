// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Only the OSC 133 options needed to distinguish valid prompt boundaries.
/// Unknown extensions are inert. A malformed known option invalidates the marker.
struct LiveParserPrompt {
    let action: Substring
    private(set) var identity: String?
    private(set) var reportsClick = false
    private(set) var movesByLine = false
    private(set) var status: UInt8?
    private(set) var hasStatusField = false
    private(set) var kind: Substring = "i"

    init?(_ text: String) {
        let fields = text.split(separator: ";", omittingEmptySubsequences: false)
        guard let first = fields.first, first.utf8.count == 1 else { return nil }
        action = first
        if action == "D", fields.count > 1 { readStatus(fields[1]) }
        for field in fields.dropFirst() {
            guard let separator = field.firstIndex(of: "=") else { continue }
            guard accept(field, separator: separator) else { return nil }
        }
    }

    private mutating func readStatus(_ raw: Substring) {
        hasStatusField = true
        if raw.utf8.allSatisfy({ (48...57).contains($0) }) { status = UInt8(raw) }
    }

    private mutating func accept(_ field: Substring, separator: Substring.Index) -> Bool {
        let key = field[..<separator]
        let value = field[field.index(after: separator)...]
        if key == "aid" { identity = String(value) }
        return validOption(key, value)
    }

    private mutating func validOption(_ key: Substring, _ value: Substring) -> Bool {
        switch key {
        case "k":
            kind = value
            return ["i", "s", "c", "r"].contains(value)
        case "cl":
            movesByLine = value == "line"
            return ["line", "m", "v", "w"].contains(value)
        case "click_events":
            reportsClick = value == "1"
            return ["0", "1", "2"].contains(value)
        case "special_key": return ["0", "1"].contains(value)
        default: return true
        }
    }

    var startsLine: Bool {
        action == "L" || ((action == "A" || action == "N") && kind != "r")
    }
}

/// One open prompt, without retaining command text or a navigation index.
/// Count from the oldest retained row. Losing that row prevents a primary
/// repaint match, but does not turn a secondary marker into a new prompt.
struct LivePromptGroup: Sendable {
    var row: Int?
    private var hasPrimary = false
    private var reusable = false

    mutating func submitted() {
        // B or I may enable reuse again, but only for a new prompt position.
        row = nil
        reusable = false
    }

    mutating func dropFirst(_ count: Int) {
        guard let row else { return }
        self.row = row < count ? nil : row - count
    }

    private mutating func mark(_ row: Int) {
        hasPrimary = true
        self.row = row
    }

    mutating func opens(_ marker: LiveParserPrompt, at row: Int) -> Bool {
        switch marker.action {
        case "A", "N": return begin(marker, at: row)
        case "P" where marker.kind == "i": mark(row)
        case "B", "I": reusable = true
        case "C", "D": submitted()
        default: break
        }
        return false
    }

    private mutating func begin(_ marker: LiveParserPrompt, at row: Int) -> Bool {
        guard marker.kind != "r" else { return false }
        let reuse = marker.kind == "s" ? hasPrimary : reusable && self.row == row
        reusable = true
        guard marker.kind != "c", marker.action == "N" || !reuse else { return false }
        mark(row)
        return marker.action == "A"
    }
}
