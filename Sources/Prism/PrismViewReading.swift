// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension NSAttributedString.Key {
    static let terminalSeparator = Self("MoonRabbitSeparator")
}

extension NSAttributedString {
    // AppKit can normalize or drop characters in RTF. Supply the styled
    // representation only if its text survives the native conversion.
    var terminalRTF: Data? {
        let range = NSRange(location: 0, length: length)
        guard let data = rtf(from: range, documentAttributes: [:]),
            let restored = NSAttributedString(rtf: data, documentAttributes: nil),
            restored.string.utf8.elementsEqual(string.utf8)
        else { return nil }
        return data
    }

    // Only tagged placeholders have a source separator. An actual U+FFFD
    // from the terminal stays literal, even adjacent to a substitution.
    fileprivate var terminalSource: NSAttributedString {
        guard string.utf16.contains(0xFFFD) else { return self }
        let result = NSMutableAttributedString(attributedString: self)
        enumerateAttributes(in: NSRange(location: 0, length: length)) { style, range, _ in
            guard let separator = style[.terminalSeparator] as? String else { return }
            result.replaceCharacters(
                in: range, with: String(repeating: separator, count: range.length))
            result.removeAttribute(.terminalSeparator, range: range)
        }
        return result
    }

    func terminalSpan(_ range: NSRange, removing separators: [Int]) -> NSAttributedString {
        let part = attributedSubstring(from: range)
        guard !separators.isEmpty else { return part.terminalSource }
        let result = NSMutableAttributedString(attributedString: part)
        for separator in separators.reversed() where NSLocationInRange(separator, range) {
            result.deleteCharacters(in: NSRange(location: separator - range.location, length: 1))
        }
        return result.terminalSource
    }
}

/// Remove only the layout separators at soft wraps. A selection containing
/// just such a separator is empty, distinct from no active selection.
struct PrismViewReading {
    let text: NSString
    private let separators: [Int]
    private let starts: [Int]

    init(_ string: String, joins: [Bool]) {
        var hidden = [Int]()
        var lines = [0]
        var row = 0
        var value = ""
        var offset = 0
        for line in string.split(separator: "\n", omittingEmptySubsequences: false) {
            if row > 0 {
                if joins.indices.contains(row), joins[row] {
                    hidden.append(offset + hidden.count)
                } else {
                    value += "\n"
                    offset += 1
                    lines.append(offset)
                }
            }
            value += line
            offset += line.utf16.count
            row += 1
        }
        separators = hidden
        starts = lines
        text = value as NSString
    }

    func logical(_ range: NSRange) -> NSRange {
        guard range.location != NSNotFound else { return range }
        let before = separators.prefix { $0 < range.location }.count
        let through = separators.prefix { $0 < NSMaxRange(range) }.count
        return NSRange(location: range.location - before, length: range.length + before - through)
    }

    // At a wrap, the start belongs to the following row and the end to the
    // previous one. Empty ranges map to the next insertion position.
    func physical(_ range: NSRange) -> NSRange? {
        guard isValid(range) else { return nil }
        var start = range.location
        var end = NSMaxRange(range)
        for separator in separators {
            if separator <= start { start += 1 }
            if separator < end { end += 1 }
        }
        return NSRange(location: start, length: max(0, end - start))
    }

    func line(for index: Int) -> Int {
        guard index <= text.length else { return NSNotFound }
        return starts.lastIndex { $0 <= index } ?? NSNotFound
    }

    func range(forLine line: Int) -> NSRange {
        guard starts.indices.contains(line) else { return Self.missing }
        let end = starts.indices.contains(line + 1) ? starts[line + 1] : text.length
        return NSRange(location: starts[line], length: end - starts[line])
    }

    static let missing = NSRange(location: NSNotFound, length: 0)

    private func isValid(_ range: NSRange) -> Bool {
        range.location >= 0 && range.location <= text.length && range.length >= 0
            && range.length <= text.length - range.location
    }

    func string(in range: NSRange) -> String? {
        guard isValid(range) else { return nil }
        return text.substring(with: range)
    }

    func attributed(_ string: NSAttributedString, in range: NSRange) -> NSAttributedString? {
        guard let layout = physical(range), NSMaxRange(layout) <= string.length else { return nil }
        return string.terminalSpan(layout, removing: separators)
    }
}

extension PrismTerminalView {
    private var sourceText: String { textStorage?.terminalSource.string ?? string }
    private var viewportReading: PrismViewReading { PrismViewReading(sourceText, joins: joins) }
    private var reading: PrismViewReading { historyReading?.document ?? viewportReading }

    func displaysSameText(as next: NSAttributedString) -> Bool {
        guard string.utf8.elementsEqual(next.string.utf8) else { return false }
        return !string.utf16.contains(0xFFFD)
            || sourceText.utf8.elementsEqual(next.terminalSource.string.utf8)
    }

    // NSTextView normally exposes no descendants, even while the Find field
    // and its feedback advertise this text view as their accessibility parent.
    override func accessibilityChildren() -> [Any]? {
        let bars = subviews.filter { $0 is TerminalFindControls && !$0.isHidden }
        return NSAccessibility.unignoredChildren(from: bars)
    }

    var selectedPlainText: String? {
        guard selectionDrag != .cancelled else { return nil }
        if !historySelections.isEmpty { return historyPlainText }
        return selectedPassage?.string
    }

    override func accessibilityValue() -> String? { reading.text as String }
    override func accessibilityNumberOfCharacters() -> Int { reading.text.length }
    override func accessibilityVisibleCharacterRange() -> NSRange {
        historyReading?.visible ?? NSRange(location: 0, length: viewportReading.text.length)
    }
    override func accessibilitySelectedText() -> String? { selectedPlainText }
    override func accessibilitySelectedTextRange() -> NSRange {
        historyReading?.selected ?? viewportReading.logical(selectedRange())
    }
    override func accessibilitySelectedTextRanges() -> [NSValue]? {
        if let historyReading { return historyReading.ranges.map { NSValue(range: $0) } }
        let sample = viewportReading
        return selectedRanges.map { NSValue(range: sample.logical($0.rangeValue)) }
    }
    override func accessibilityString(for range: NSRange) -> String? {
        reading.string(in: range)
    }

    override func setAccessibilitySelectedTextRange(_ range: NSRange) {
        if let historyReading {
            guard let ends = historyReading.endpoints(for: range) else { return }
            selectHistory(from: ends.first, to: ends.last)
            return
        }
        guard let layout = viewportReading.physical(range) else { return }
        setSelectedRange(layout)
    }

    override func setAccessibilitySelectedTextRanges(_ ranges: [NSValue]?) {
        guard let ranges, !ranges.isEmpty else { return }
        if ranges.count == 1 { return setAccessibilitySelectedTextRange(ranges[0].rangeValue) }
        let history = historyReading
        let sample = history?.document ?? viewportReading
        let layout = ranges.compactMap { value -> NSRange? in
            if let history { return history.local(value.rangeValue) }
            return sample.physical(value.rangeValue)
        }
        guard layout.count == ranges.count else { return }
        selectedRanges = layout.map { NSValue(range: $0) }
    }

    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        if let historyReading { return historyReading.attributed(range, in: self) }
        return viewportReading.attributed(attributedString(), in: range)
    }

    override func accessibilityRTF(for range: NSRange) -> Data? {
        accessibilityAttributedString(for: range)?.terminalRTF
    }

    override func accessibilityStyleRange(for index: Int) -> NSRange {
        if let historyReading { return historyReading.style(at: index, in: self) }
        let sample = viewportReading
        guard let layout = sample.physical(NSRange(location: index, length: 1)) else {
            return PrismViewReading.missing
        }
        return sample.logical(super.accessibilityStyleRange(for: layout.location))
    }

    override func accessibilityInsertionPointLineNumber() -> Int {
        if let historyReading {
            return historyReading.document.line(for: historyReading.selected.location)
        }
        let sample = viewportReading
        return sample.line(for: sample.logical(selectedRange()).location)
    }

    override func accessibilityRange(forLine line: Int) -> NSRange { reading.range(forLine: line) }
    override func accessibilityLine(for index: Int) -> Int { reading.line(for: index) }

    override func accessibilityRange(for index: Int) -> NSRange {
        let text = reading.text
        guard index >= 0, index < text.length else { return PrismViewReading.missing }
        return text.rangeOfComposedCharacterSequence(at: index)
    }

    override func accessibilityFrame(for range: NSRange) -> NSRect {
        if let historyReading {
            guard let layout = historyReading.local(range, clipping: true) else { return .zero }
            return super.accessibilityFrame(for: layout)
        }
        guard let layout = viewportReading.physical(range) else { return .zero }
        return super.accessibilityFrame(for: layout)
    }

    override func accessibilityRange(for point: NSPoint) -> NSRange {
        let local = super.accessibilityRange(for: point)
        return historyReading?.logical(local) ?? viewportReading.logical(local)
    }
}
