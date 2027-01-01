// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Terminal interpretation has no access to the child, display or pasteboard.
/// The other page stays intact across a switch, including partial wrap state.
struct LiveTerminal: Sendable {
    var page: LivePage
    private var other: LivePage
    private let historyLimit: Int
    var alternate: Bool { page.alternate }
    var mouse = LiveMouse()
    var history = LiveCommandHistory()
    var tabs = LiveTabStops()
    private var hyperlink: LiveHyperlink?
    var applicationCursor = false
    var bracketedPaste = false
    var focusReporting = false
    var showCursor = true
    var origin = false
    var insert = false
    var wrap = true
    var style = LiveStyle()
    private var graphics = LiveGraphicSets()
    private static let initialRendition = (LiveStyle(), LiveGraphicSets())
    private var saved = LiveTerminal.initialRendition
    private var otherSaved = LiveTerminal.initialRendition
    private var normalRendition = LiveTerminal.initialRendition

    init(size: LiveSize, historyLimit: Int) {
        self.historyLimit = historyLimit
        page = LivePage(
            columns: size.columns, rows: size.rows, historyLimit: historyLimit, alternate: false)
        other = LivePage(columns: size.columns, rows: size.rows, historyLimit: 0, alternate: true)
    }

    mutating func resize(_ size: LiveSize) {
        mouse.cancel()
        page.resize(columns: size.columns, rows: size.rows)
        other.resize(columns: size.columns, rows: size.rows)
    }

    // OSC 8 is independent of SGR resets and saved cursor rendition.
    private var printStyle: LiveStyle {
        var printed = style
        printed.link = hyperlink
        return printed
    }

    /// Only in parser ground state. Consume one line control or a printable
    /// prefix. Insertion and disabled wrap need per-glyph cursor decisions.
    mutating func consumeText(_ bytes: inout ArraySlice<UInt8>) -> Bool {
        if bytes.first == 10 || bytes.first == 13 {
            _ = control(bytes.removeFirst())
            return true
        }
        guard wrap, !insert, !graphics.active else { return false }
        let run = bytes.prefix { (32...126).contains($0) }
        guard !run.isEmpty else { return false }
        page.printASCII(run, style: printStyle)
        bytes.removeFirst(run.count)
        return true
    }

    mutating func printScalar(_ scalar: Unicode.Scalar) {
        page.print(graphics.translate(scalar), style: printStyle, wrap: wrap, insert: insert)
    }

    mutating func apply(_ token: LiveToken) -> LiveEffect? {
        switch token {
        case .print(let scalar):
            printScalar(scalar)
        case .control(let code): return control(code)
        case .escape(let code, let bank): return applyEscape(code, bank: bank)
        case .csi(let prefix, let parameters, let final, let intermediate):
            return command(
                LiveCommand(
                    prefix: prefix, parameters: parameters, final: final, intermediate: intermediate
                ))
        case .osc(let packet, let bell): return report(packet, bell: bell)
        }
        return nil
    }

}

extension LiveTerminal {
    private mutating func report(_ packet: LiveReport, bell: Bool) -> LiveEffect? {
        switch packet {
        case .text(0, let text), .text(2, let text): return .title(text)
        case .text(8, let text):
            let destination = text.firstIndex(of: ";").map { text[text.index(after: $0)...] }
            hyperlink = destination.flatMap { $0.isEmpty ? nil : LiveHyperlink(String($0)) }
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
            page.lineFeed(background: style.background)
        }
        history.record(marker, in: &page)
        guard page.prompt.opens(marker, at: page.historyCount + page.row) else { return nil }
        return .report(code: 133, text: text)
    }

    private mutating func control(_ code: UInt8) -> LiveEffect? {
        switch code {
        case 7: return .bell
        case 8...13: moveCursor(code)
        case 14, 15: graphics.shifted = code == 14
        default: break
        }
        return nil
    }

    private mutating func moveCursor(_ code: UInt8) {
        switch code {
        case 8, 13: page.move(row: page.row, column: code == 8 ? page.column - 1 : 0)
        case 9: tab(by: 1)
        default: page.lineFeed(background: style.background)
        }
    }

    private mutating func applyEscape(_ code: UInt8, bank: LiveGraphicSets.Bank?) -> LiveEffect? {
        guard let bank else { return escape(code) }
        graphics.designate(bank, graphics: code == 48)
        return nil
    }

    private mutating func escape(_ code: UInt8) -> LiveEffect? {
        switch Unicode.Scalar(code) {
        case "7", "8": remember(saving: code == 55)
        case "D", "E", "M": index(Unicode.Scalar(code))
        case "H": tabs.set(at: page.column)
        case "c": return reset()
        default: break
        }
        return nil
    }

    private mutating func index(_ action: Unicode.Scalar) {
        if action == "M" { return page.reverseIndex(background: style.background) }
        let column = action == "E" ? 0 : page.column
        page.lineFeed(background: style.background)
        page.move(row: page.row, column: column)
    }

    private mutating func reset() -> LiveEffect? {
        guard let size = LiveSize(columns: page.columns, rows: page.rows) else { return nil }
        self = Self(size: size, historyLimit: historyLimit)
        return .reset
    }

    mutating func remember(saving: Bool) {
        if saving {
            page.save()
            saved = (style, graphics)
        } else {
            page.restore()
            (style, graphics) = saved
        }
    }

    mutating func selectAlternate(_ enabled: Bool, mode: Int) {
        guard alternate != enabled else { return }
        mouse.cancel()
        let clear = enabled ? mode == 1049 : mode == 1047
        if enabled { normalRendition = (style, graphics) }
        page.prompt.submitted()
        page.followOutput()
        swap(&page, &other)
        swap(&saved, &otherSaved)
        if clear {
            let blank = LivePage(
                columns: page.columns, rows: page.rows, historyLimit: 0, alternate: true)
            if enabled {
                page = blank
                saved = Self.initialRendition
            } else {
                other = blank
                otherSaved = Self.initialRendition
            }
        }
        if !enabled { (style, graphics) = normalRendition }
    }
}
