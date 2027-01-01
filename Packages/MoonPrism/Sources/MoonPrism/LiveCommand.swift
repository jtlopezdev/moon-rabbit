// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// VT parameters use one-based positions and a missing or zero count means one.
struct LiveCommand {
    let prefix: UInt8?
    let parameters: [Int]
    let final: UInt8
    let intermediate: UInt8?
    var action: Unicode.Scalar { Unicode.Scalar(final) }
    var first: Int { parameters.first ?? 0 }
    var second: Int { parameters.dropFirst().first ?? 0 }
    var count: Int { max(1, first) }
}

extension LiveTerminal {
    mutating func command(_ value: LiveCommand) -> LiveEffect? {
        if let intermediate = value.intermediate {
            guard intermediate == 36, value.action == "p" else { return nil }
            return modeReport(value.first, privateMode: value.prefix == 63)
        }
        switch value.prefix {
        case 63:
            return privateCommand(value)
        case nil:
            return standard(value)
        default:
            return nil
        }
    }

    private mutating func privateCommand(_ value: LiveCommand) -> LiveEffect? {
        switch value.action {
        case "h", "l":
            for mode in value.parameters { set(mode: mode, on: value.action == "h") }
        case "n" where value.first == 6: return cursorReport(prefix: "?")
        default: break
        }
        return nil
    }

    private mutating func set(mode: Int, on: Bool) {
        switch mode {
        case 1: applicationCursor = on
        case 2004: bracketedPaste = on
        default: setReportMode(mode, on)
        }
    }

    private mutating func setReportMode(_ mode: Int, _ on: Bool) {
        switch mode {
        case 9, 1000, 1002, 1003: mouse.tracking = on ? mode : nil
        case 1004: focusReporting = on
        case 1006: mouse.sgr = on
        default: setDisplayMode(mode, on)
        }
    }

    private mutating func setDisplayMode(_ mode: Int, _ on: Bool) {
        switch mode {
        case 6:
            origin = on
            page.move(row: home, column: 0)
        case 7: wrap = on
        case 25: showCursor = on
        default: setPageMode(mode, on)
        }
    }

    private mutating func setPageMode(_ mode: Int, _ on: Bool) {
        switch mode {
        case 47, 1047, 1049: selectAlternate(on, mode: mode)
        case 1048: remember(saving: on)
        default: break
        }
    }

    // DECRQM reads the live state without moving the cursor or ending a
    // pending wrap. Unrecognized modes must not look like supported resets.
    private func modeReport(_ mode: Int, privateMode: Bool) -> LiveEffect {
        let enabled = privateMode ? privateModeState(mode) : (mode == 4 ? insert : nil)
        let status = enabled.map { $0 ? 1 : 2 } ?? 0
        let prefix = privateMode ? "?" : ""
        return .reply(Array("\u{1b}[\(prefix)\(mode);\(status)$y".utf8))
    }

    private func privateModeState(_ mode: Int) -> Bool? {
        switch mode {
        case 1: applicationCursor
        case 2004: bracketedPaste
        default: reportModeState(mode)
        }
    }

    private func reportModeState(_ mode: Int) -> Bool? {
        switch mode {
        case 9, 1000, 1002, 1003: mouse.tracking == mode
        case 1004: focusReporting
        case 1006: mouse.sgr
        default: displayModeState(mode)
        }
    }

    private func displayModeState(_ mode: Int) -> Bool? {
        switch mode {
        case 6: origin
        case 7: wrap
        case 25: showCursor
        case 47, 1047, 1049: alternate
        default: nil
        }
    }

    private mutating func standard(_ value: LiveCommand) -> LiveEffect? {
        switch value.action {
        case "m": style.apply(value.parameters)
        case "n", "c", "t": return query(value)
        case "h", "l":
            insert = value.parameters.contains(4) ? value.action == "h" : insert
        case "s", "u": remember(saving: value.action == "s")
        default: updatePage(value)
        }
        return nil
    }

    private func query(_ value: LiveCommand) -> LiveEffect? {
        switch (value.action, value.first) {
        case ("n", 5): return .reply(Array("\u{1b}[0n".utf8))
        case ("n", 6): return cursorReport(prefix: "")
        case ("c", 0): return .reply(Array("\u{1b}[?1;2c".utf8))
        case ("t", 18): return .reply(Array("\u{1b}[8;\(page.rows);\(page.columns)t".utf8))
        default: return nil
        }
    }

    private func cursorReport(prefix: String) -> LiveEffect {
        let row = max(0, page.row - home) + 1
        return .reply(Array("\u{1b}[\(prefix)\(row);\(page.column + 1)R".utf8))
    }

    private var home: Int { origin ? page.top : 0 }

    private mutating func updatePage(_ value: LiveCommand) {
        switch value.action {
        case "J": page.eraseDisplay(value.first, background: style.background)
        case "K": page.eraseLine(value.first, background: style.background)
        case "X": page.eraseCells(value.count, background: style.background)
        case "r": setMargins(value)
        default: edit(value)
        }
    }

    private mutating func setMargins(_ value: LiveCommand) {
        let top = value.count - 1
        let bottom = (value.second == 0 ? page.rows : value.second) - 1
        guard top < bottom, bottom < page.rows else { return }
        page.margins(top: top, bottom: bottom)
        page.move(row: home, column: 0)
    }

    private mutating func edit(_ value: LiveCommand) {
        switch value.action {
        case "L", "M":
            page.editLines(
                value.action == "L" ? value.count : -value.count, background: style.background)
        case "@", "P":
            page.editCells(
                value.action == "@" ? value.count : -value.count, background: style.background)
        case "S", "T":
            page.scroll(
                value.action == "S" ? value.count : -value.count, background: style.background)
        default: position(value)
        }
    }

    private mutating func position(_ value: LiveCommand) {
        switch value.action {
        case "H", "f", "d":
            let row = min(home + value.count - 1, origin ? page.bottom : page.rows - 1)
            let column = value.action == "d" ? page.column : max(0, value.second - 1)
            page.move(row: row, column: column)
        case "G", "\u{60}": page.move(row: page.row, column: value.count - 1)
        case "I", "Z", "g": tabulation(value)
        case "C", "a", "D":
            let delta = value.action == "D" ? -value.count : value.count
            page.move(row: page.row, column: page.column + delta)
        default: vertical(value)
        }
    }

    private mutating func tabulation(_ value: LiveCommand) {
        if value.action == "g" {
            tabs.clear(value.first, at: page.column)
        } else {
            tab(by: value.action == "I" ? value.count : -value.count)
        }
    }

    private mutating func vertical(_ value: LiveCommand) {
        let column: Int
        switch value.action {
        case "A", "B", "e": column = page.column
        case "E", "F": column = 0
        default: return
        }
        let up = value.action == "A" || value.action == "F"
        let start = page.row >= page.top ? page.top : 0
        let end = page.row <= page.bottom ? page.bottom : page.rows - 1
        let row = up ? max(start, page.row - value.count) : min(end, page.row + value.count)
        page.move(row: row, column: column)
    }
}
