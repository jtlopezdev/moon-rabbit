// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension NSAttributedString.Key {
    static let terminalHyperlink = Self("MoonRabbitHyperlink")
}

enum PrismLink: Equatable {
    case path(String)
    case visible(URL)
    case labeled(URL)

    static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.path(let a), .path(let b)): a.utf8.elementsEqual(b.utf8)
        case (.visible(let a), .visible(let b)), (.labeled(let a), .labeled(let b)): a == b
        default: false
        }
    }
}

extension PrismLinks {
    func link(at index: Int) -> PrismLink? {
        guard let session else { return nil }
        let view = session.terminal
        guard let storage = view.textStorage, index >= 0, index < storage.length else { return nil }
        let explicit =
            storage.attribute(.terminalHyperlink, at: index, effectiveRange: nil) as? String
        let destination = explicit.flatMap(terminalWebURL)
        let visible = Self.webAddress(
            in: view.string, at: index, joins: view.joins, clips: session.machine.viewportClips)
        if explicit != nil, destination != visible { return destination.map(PrismLink.labeled) }
        if let visible { return .visible(visible) }
        guard explicit == nil else { return nil }
        return token(at: index).map(PrismLink.path)
    }

    private static let detector = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func webAddress(
        in display: String, at index: Int, joins: [Bool], clips: [RowClip]
    ) -> URL? {
        guard let visible = visibleWord(in: display, at: index, joins: joins, clips: clips)
        else { return nil }
        let word = visible.text
        let range = NSRange(location: 0, length: word.utf16.count)
        let matches = detector?.matches(in: word, range: range)
        guard let match = matches?.first(where: { NSLocationInRange(visible.offset, $0.range) })
        else { return nil }
        return terminalWebURL((word as NSString).substring(with: match.range))
    }

    // Only consider a visible, explicit path token. Never infer a path from
    // hidden hyperlink metadata or from the app's own current directory.
    static func token(
        in display: String, at index: Int, joins: [Bool] = [], clips: [RowClip] = []
    ) -> String? {
        guard let value = visibleWord(in: display, at: index, joins: joins, clips: clips)?.text
        else { return nil }
        return value.hasPrefix("./") || value.hasPrefix("../") || value.hasPrefix("/") ? value : nil
    }

    struct Word {
        let text: String
        let range: NSRange
        let offset: Int
    }

    static func visibleWord(
        in display: String, at index: Int, joins: [Bool], clips: [RowClip]
    ) -> Word? {
        guard index >= 0, index < display.utf16.count else { return nil }
        let sample = PrismViewReading(display, joins: joins)
        let position = sample.logical(NSRange(location: index, length: 0)).location
        let text = sample.text as String
        guard position < text.utf16.count else { return nil }
        let cursor = String.Index(utf16Offset: position, in: text)
        guard !text[cursor].isWhitespace else { return nil }
        let start = text[..<cursor].lastIndex(where: \.isWhitespace).map { text.index(after: $0) }
        // A leading slash can be the tail of a web URL whose first row is offscreen.
        if start == nil && joins.first == true { return nil }
        let suffix = text[cursor...].prefix { !$0.isWhitespace }
        let range = (start ?? text.startIndex)..<suffix.endIndex
        guard let visible = sample.physical(NSRange(range, in: text)),
            !clipped(visible, in: display, clips: clips)
        else { return nil }
        return Word(
            text: String(text[range]), range: visible,
            offset: position - range.lowerBound.utf16Offset(in: text))
    }

    // Check both ends and every intermediate wrap. A narrowed alternate
    // page can hide columns between two otherwise visible fragments.
    private static func clipped(
        _ range: NSRange, in display: String, clips: [RowClip]
    ) -> Bool {
        let span = range.location...NSMaxRange(range)
        let rows = display.split(separator: "\n", omittingEmptySubsequences: false)
        var position = 0
        for (row, clip) in zip(rows, clips) {
            if clip.start && span.contains(position) { return true }
            position += row.utf16.count
            if clip.end && span.contains(position) { return true }
            position += 1
        }
        return false
    }

    func token(at index: Int) -> String? {
        guard let session else { return nil }
        let view = session.terminal
        return Self.token(
            in: view.string, at: index, joins: view.joins, clips: session.machine.viewportClips)
    }
}
