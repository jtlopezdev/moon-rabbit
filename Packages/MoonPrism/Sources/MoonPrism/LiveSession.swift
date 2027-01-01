// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Physical PTY geometry. Both pages must be able to fit a double-width glyph.
public struct LiveSize: Sendable, Equatable {
    static let maximumColumns = 1_000
    public let columns: Int
    public let rows: Int

    public init?(columns: Int, rows: Int) {
        guard (2...Self.maximumColumns).contains(columns), (1...500).contains(rows) else {
            return nil
        }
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
    private var focused = true
    var wheel = LiveWheelAccumulator()

    public init(size: LiveSize, historyLimit: Int = 2_000) {
        self.size = size
        terminal = LiveTerminal(size: size, historyLimit: max(0, min(historyLimit, 20_000)))
    }

    public var columns: Int { size.columns }
    public var rows: Int { size.rows }
    public var historyCount: Int { terminal.page.historyCount }
    public var scrolledBack: Int { terminal.page.scrolledBack }
    public var alternate: Bool { terminal.alternate }
    public var applicationCursor: Bool { terminal.applicationCursor }
    public var bracketedPaste: Bool { terminal.bracketedPaste }

    public var hasPrompt: Bool { terminal.history.hasStarted && terminal.page.containsPrompt }

    /// Surviving prompts in command order, independent of cursor movement.
    public var commands: [LiveCommandLocation] { terminal.page.commandLocations() }

    public var cursor: (row: Int, column: Int)? {
        guard scrolledBack == 0, terminal.showCursor, phase == .running else { return nil }
        return (terminal.page.row, terminal.page.column)
    }

    public func viewport() -> [[LiveCell]] { terminal.page.cells(padded: true) }

    /// Same rows as viewport(), omitting padding after each stored prefix.
    /// Read viewportBackgrounds for colored padding outside the text.
    public var viewportContent: [[LiveCell]] { terminal.page.cells(padded: false) }

    /// Erased padding in row and column order, separate from printable text.
    public var viewportBackgrounds: [LiveBackgroundRun] { terminal.page.viewportBackgrounds }

    /// A read-only snapshot of the current page, including scrollback.
    public var document: LiveDocument { terminal.page.document }

    public var viewportJoins: [Bool] { terminal.page.viewportJoins }

    /// Compare the cells backing whole physical rows in two presentations.
    /// False also covers an independent rendering of the same text. This
    /// checks the current layout, not a continuous path of original writes.
    public func sharesViewportRows(_ range: Range<Int>, with earlier: Self) -> Bool {
        guard size == earlier.size, alternate == earlier.alternate,
            !range.isEmpty, range.lowerBound >= 0, range.upperBound <= rows
        else { return false }
        return terminal.page.sharesRows(range, with: earlier.terminal.page)
    }

    /// Includes deleted predecessors, hidden columns and offscreen continuations.
    public var viewportClips: [LiveRowClip] { terminal.page.viewportClips }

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
        return terminal.page.captureViewport(byteLimit: byteLimit)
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

    /// Sessions start focused. Supply the actual host focus even before launch
    /// or while reporting is off. Only a change with mode 1004 set sends a reply.
    public mutating func focus(_ focused: Bool) -> LiveEffect? {
        guard self.focused != focused else { return nil }
        self.focused = focused
        if !focused { cancelMouse() }
        guard phase == .running, terminal.focusReporting else { return nil }
        return .reply(Array((focused ? "\u{1b}[I" : "\u{1b}[O").utf8))
    }

    mutating func input(_ bytes: [UInt8], admitted: Bool) -> LiveEffect? {
        guard phase == .running, !bytes.isEmpty else { return nil }
        if admitted { terminal.page.followOutput() }
        return .input(bytes)
    }

    public mutating func receive(_ bytes: ArraySlice<UInt8>) -> [LiveEffect] {
        guard phase == .running else { return [] }
        if bytes.count == 1, let byte = bytes.first, (32...126).contains(byte), parser.isGround {
            terminal.printScalar(Unicode.Scalar(byte))
            return []
        }
        var effects = [LiveEffect]()
        var remaining = bytes
        while let byte = remaining.first {
            if byte < 128, remaining.count > 1, parser.isGround, terminal.consumeText(&remaining) {
                continue
            }
            parser.accept(remaining.removeFirst()) { token in
                if let effect = terminal.apply(token) { effects.append(effect) }
            }
        }
        return effects
    }

    /// Commit one observed rectangle, including the inactive page.
    public mutating func resize(_ destination: LiveSize) -> Bool {
        guard phase != .closed, size != destination else { return false }
        terminal.resize(destination)
        size = destination
        return true
    }

    public mutating func scroll(by lines: Int) {
        guard phase != .closed else { return }
        let before = scrolledBack
        terminal.page.scrollViewport(by: lines)
        if before != scrolledBack { cancelMouse() }
    }

    public mutating func clearHistory() {
        guard phase != .closed else { return }
        terminal.page.eraseDisplay(3)
    }

    public mutating func end(_ reason: LiveEnd) -> Bool {
        guard phase == .running else { return false }
        if let token = parser.finish() { _ = terminal.apply(token) }
        phase = .ended(reason)
        return true
    }

    public mutating func close() -> Bool {
        guard phase != .closed else { return false }
        phase = .closed
        return true
    }
}

extension LiveSession {
    var mouse: LiveMouse {
        _read { yield terminal.mouse }
        _modify { yield &terminal.mouse }
    }

    func promptClick(column: Int, row: Int) -> [UInt8] {
        guard phase == .running else { return [] }
        return terminal.history.click(
            in: terminal.page, column: column, row: row, applicationCursor: applicationCursor)
    }
}
