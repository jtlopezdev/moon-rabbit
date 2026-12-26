// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Terminal interpretation has no access to the child, display or pasteboard.
/// The other page stays intact across a switch, including partial wrap state.
struct LiveTerminal: Sendable {
    var page: LivePage
    private var other: LivePage
    private let historyLimit: Int
    private(set) var viewportResets: UInt64 = 0
    private(set) var alternate = false
    var mouseTracking = false
    var sgrMouse = false
    private var hyperlink: String?
    var applicationCursor = false
    var bracketedPaste = false
    var showCursor = true
    var origin = false
    var insert = false
    var wrap = true
    var style = LiveStyle()
    private var saved = LiveStyle()
    private var otherSaved = LiveStyle()
    private var normalStyle = LiveStyle()
    private var prompt = LivePromptGroup()

    init(size: LiveSize, historyLimit: Int) {
        self.historyLimit = historyLimit
        page = LivePage(
            columns: size.columns, rows: size.rows, historyLimit: historyLimit, alternate: false)
        other = LivePage(columns: size.columns, rows: size.rows, historyLimit: 0, alternate: true)
    }

    mutating func resize(_ size: LiveSize) {
        page.resize(columns: size.columns, rows: size.rows)
        other.resize(columns: size.columns, rows: size.rows)
    }

    mutating func apply(_ token: LiveToken) -> LiveEffect? {
        switch token {
        case .print(let scalar):
            // OSC 8 is independent of SGR resets and saved cursor rendition.
            var printed = style
            printed.hyperlink = hyperlink
            page.print(scalar, style: printed, wrap: wrap, insert: insert)
        case .control(let code): return control(code)
        case .escape(let code): return escape(code)
        case .csi(let prefix, let parameters, let final):
            return command(LiveCommand(prefix: prefix, parameters: parameters, final: final))
        case .osc(let packet, let bell): return report(packet, bell: bell)
        }
        return nil
    }

    private mutating func report(_ packet: LiveReport, bell: Bool) -> LiveEffect? {
        switch packet {
        case .text(0, let text), .text(2, let text): return .title(text)
        case .text(8, let text):
            let destination = text.firstIndex(of: ";").map { text[text.index(after: $0)...] }
            hyperlink = destination.flatMap { $0.isEmpty ? nil : String($0) }
            return nil
        case .text(133, let text): return promptBoundary(text)
        default: return hostReport(packet, bell: bell)
        }
    }

    private func hostReport(_ packet: LiveReport, bell: Bool) -> LiveEffect? {
        switch packet {
        case .text(7501, "?"):
            return .reply(Array(("\u{1b}]7501;?" + (bell ? "\u{7}" : "\u{1b}\\")).utf8))
        case .text(9, _), .text(52, _), .text(777, _), .text(7501, _), .kittyNotification:
            return .report(packet)
        default: return nil
        }
    }

    private mutating func promptBoundary(_ text: String) -> LiveEffect? {
        guard !alternate, let marker = LiveParserPrompt(text) else { return nil }
        if marker.startsLine && (page.column != 0 || page.pending) {
            page.move(row: page.row, column: 0)
            page.lineFeed()
        }
        let row = page.scrollCount &+ UInt64(page.row)
        guard prompt.opens(marker, at: row) else { return nil }
        return .report(code: 133, text: text)
    }

    private mutating func control(_ code: UInt8) -> LiveEffect? {
        switch code {
        case 7: return .bell
        case 8, 13: page.move(row: page.row, column: code == 8 ? page.column - 1 : 0)
        case 9: page.move(row: page.row, column: (page.column / 8 + 1) * 8)
        case 10...12: page.lineFeed()
        default: break
        }
        return nil
    }

    private mutating func escape(_ code: UInt8) -> LiveEffect? {
        switch Unicode.Scalar(code) {
        case "7", "8": remember(saving: code == 55)
        case "D", "E":
            let column = code == 69 ? 0 : page.column
            page.lineFeed()
            page.move(row: page.row, column: column)
        case "M": page.reverseIndex()
        case "c": return reset()
        default: break
        }
        return nil
    }

    private mutating func reset() -> LiveEffect? {
        guard let size = LiveSize(columns: page.columns, rows: page.rows) else { return nil }
        let generation = viewportResets
        self = Self(size: size, historyLimit: historyLimit)
        viewportResets = generation &+ 1
        return .reset
    }

    mutating func eraseDisplay(_ mode: Int) {
        page.eraseDisplay(mode)
        // Even if later bytes replenish history in the same read, the
        // original viewport stopped existing at this instruction.
        if mode == 3 { viewportResets &+= 1 }
    }

    mutating func remember(saving: Bool) {
        if saving {
            page.save()
            saved = style
        } else {
            page.restore()
            style = saved
        }
    }

    mutating func selectAlternate(_ enabled: Bool, mode: Int) {
        guard alternate != enabled else { return }
        let clear = enabled ? mode == 1049 : mode == 1047
        if enabled { normalStyle = style }
        prompt.submitted()
        alternate = enabled
        viewportResets &+= 1
        swap(&page, &other)
        swap(&saved, &otherSaved)
        if clear {
            let blank = LivePage(
                columns: page.columns, rows: page.rows, historyLimit: 0, alternate: true)
            if enabled {
                page = blank
                saved = LiveStyle()
            } else {
                other = blank
                otherSaved = LiveStyle()
            }
        }
        if !enabled { style = normalStyle }
    }
}
