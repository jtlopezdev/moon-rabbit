// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Physical PTY geometry. Both pages must be able to fit a double-width glyph.
public struct LiveSize: Sendable, Equatable {
    public let columns: Int
    public let rows: Int

    public init?(columns: Int, rows: Int) {
        guard (2...1_000).contains(columns), (1...500).contains(rows) else { return nil }
        self.columns = columns
        self.rows = rows
    }
}

/// Only the host performs I/O. A terminal report must not acknowledge user work.
public enum LiveEffect: Sendable, Equatable {
    case input([UInt8])
    case reply([UInt8])
    case title(String)
    case bell
    /// A full terminal reset (RIS), in order with surrounding reports.
    case reset
    case report(LiveReport)

    public static func report(code: Int, text: String) -> Self {
        .report(.text(code: code, text: text))
    }
}

public enum LiveEnd: Sendable, Equatable {
    case exited(Int32?)
    case launchFailed
}

public enum LivePhase: Sendable, Equatable {
    case ready
    case running
    case ended(LiveEnd)
    case closed
}

/// The physical row's visible text, its unwritten suffix in columns and
/// whether it continues the previous row or starts with a wide glyph.
/// Concealed text is masked.
public typealias LiveTextRow = (text: String, unused: Int, joined: Bool, startsWide: Bool)

/// Edges where a visible fragment may be missing adjacent text.
public typealias LiveRowClip = (start: Bool, end: Bool)

/// An ordered continuation for one child. Copies have no connection to that child.
public struct LiveSession: Sendable {
    public private(set) var phase = LivePhase.ready
    public private(set) var size: LiveSize
    private var parser = LiveParser()
    private var terminal: LiveTerminal
    private var offset = 0

    public init(size: LiveSize, historyLimit: Int = 2_000) {
        self.size = size
        terminal = LiveTerminal(size: size, historyLimit: max(0, min(historyLimit, 20_000)))
    }

    public var columns: Int { size.columns }
    public var rows: Int { size.rows }
    public var historyCount: Int { terminal.page.historyCount }
    public var scrolledBack: Int { offset }
    public var alternate: Bool { terminal.alternate }
    public var applicationCursor: Bool { terminal.applicationCursor }
    public var bracketedPaste: Bool { terminal.bracketedPaste }

    public var cursor: (row: Int, column: Int)? {
        guard offset == 0, terminal.showCursor, phase == .running else { return nil }
        return (terminal.page.row, terminal.page.column)
    }

    public func viewport() -> [[LiveCell]] { terminal.page.viewport(back: offset) }

    public var viewportJoins: [Bool] { terminal.page.viewportJoins(back: offset) }

    /// Compare the cells backing whole physical rows in two presentations.
    /// False also covers an independent rendering of the same text. This
    /// checks the current layout, not a continuous path of original writes.
    public func sharesViewportRows(_ range: Range<Int>, with earlier: Self) -> Bool {
        guard size == earlier.size, alternate == earlier.alternate,
            !range.isEmpty, range.lowerBound >= 0, range.upperBound <= rows
        else { return false }
        return terminal.page.sharesRows(
            range, back: offset, with: earlier.terminal.page, previousBack: earlier.offset)
    }

    /// Includes deleted predecessors, hidden columns and offscreen continuations.
    public var viewportClips: [LiveRowClip] { terminal.page.viewportClips(back: offset) }

    /// Sample the active page including history, excluding hidden columns.
    public func textRows() -> [LiveTextRow] { terminal.page.textRows() }

    /// Return the earlier physical row range that still forms a prefix of
    /// this history, ending just before the earlier row at `end`. Require
    /// hard line boundaries at both ends. On nil, sample the text again.
    /// This checks spelling and layout, not the survival of original writes.
    public func retainedLinePrefix(of earlier: Self, endingBefore end: Int) -> Range<Int>? {
        guard !alternate, !earlier.alternate, size == earlier.size,
            end > 0, end < earlier.historyCount
        else { return nil }
        let old = earlier.terminal.page
        let page = terminal.page
        // Scrolling only suggests an alignment. Check every row there, even
        // if the two pages have identical dimensions and scroll counters.
        let departures = page.scrollCount &- old.scrollCount
        guard departures < historyCount else { return nil }
        let start = earlier.historyCount - (historyCount - Int(departures))
        guard start >= 0, start < end else { return nil }
        let range = start..<end
        guard !old.retained[start].joined, !old.retained[end].joined,
            !page.retained[range.count].joined,
            page.retained.prefix(range.count).elementsEqual(
                old.retained[range], by: { $0.sharesLayout(with: $1) })
        else { return nil }
        return range
    }

    public func captureViewport(byteLimit: Int) -> ReadingCapture {
        guard phase != .closed else { return .unavailable }
        return terminal.page.captureViewport(back: offset, byteLimit: byteLimit)
    }

    /// Export the active page. The saved main page is private while an alternate is visible.
    public func export() -> String { terminal.page.export() }

    public mutating func start() -> Bool {
        guard phase == .ready else { return false }
        phase = .running
        return true
    }

    public mutating func input(_ bytes: [UInt8]) -> LiveEffect? {
        input(bytes, admitted: true)
    }

    mutating func input(_ bytes: [UInt8], admitted: Bool) -> LiveEffect? {
        guard phase == .running, !bytes.isEmpty else { return nil }
        if admitted { offset = 0 }
        return .input(bytes)
    }

    public mutating func receive(_ bytes: ArraySlice<UInt8>) -> [LiveEffect] {
        guard phase == .running else { return [] }
        var effects = [LiveEffect]()
        let anchor = viewportAnchor
        for byte in bytes {
            for token in parser.accept(byte) {
                if let effect = terminal.apply(token) { effects.append(effect) }
            }
        }
        restoreViewport(anchor)
        return effects
    }

    private var viewportAnchor: (resets: UInt64, scrolls: UInt64) {
        (terminal.viewportResets, terminal.page.scrollCount)
    }

    private mutating func restoreViewport(_ anchor: (resets: UInt64, scrolls: UInt64)) {
        guard offset != 0 else { return }
        let follow = anchor.resets != terminal.viewportResets
        scroll(by: follow ? -offset : Int(clamping: terminal.page.scrollCount &- anchor.scrolls))
    }

    /// Commit one observed rectangle, including the inactive page.
    public mutating func resize(_ destination: LiveSize) -> Bool {
        guard phase != .closed, size != destination else { return false }
        terminal.resize(destination)
        size = destination
        offset = min(offset, historyCount)
        return true
    }

    /// Propose SGR wheel presses at a zero-based cell. Otherwise the host
    /// scrolls locally. Bound a single gesture even for extreme host deltas.
    public func wheelReport(lines: Int, column: Int, row: Int) -> [UInt8]? {
        guard phase == .running, offset == 0, lines != 0,
            terminal.mouseTracking, terminal.sgrMouse
        else { return nil }
        let x = min(max(0, column), columns - 1) + 1
        let y = min(max(0, row), rows - 1) + 1
        let press = "\u{1b}[<\(lines > 0 ? 64 : 65);\(x);\(y)M"
        return Array(String(repeating: press, count: Int(min(lines.magnitude, 500))).utf8)
    }

    public mutating func scroll(by lines: Int) {
        guard phase != .closed else { return }
        offset += min(max(lines, -offset), historyCount - offset)
    }

    public mutating func clearHistory() {
        guard phase != .closed else { return }
        terminal.page.eraseDisplay(3)
        offset = 0
    }

    public mutating func end(_ reason: LiveEnd) -> Bool {
        guard phase == .running else { return false }
        let anchor = viewportAnchor
        for token in parser.finish() { _ = terminal.apply(token) }
        restoreViewport(anchor)
        phase = .ended(reason)
        return true
    }

    public mutating func close() -> Bool {
        guard phase != .closed else { return false }
        phase = .closed
        return true
    }
}
