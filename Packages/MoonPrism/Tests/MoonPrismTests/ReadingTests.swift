// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

@Test func fullSelectionHasNoExcerptLimitOrWhitespaceFilter() {
    let row = String(repeating: "x", count: 65) + " 界e\u{301} \n"
    let selection = String(repeating: row, count: 20_000) + " "
    let first = Reading.capture(selection, byteLimit: .max)
    guard case .unavailable = Reading.capture(nil, byteLimit: .max),
        case .empty = Reading.capture("", byteLimit: .max),
        case .unavailable = Reading.capture(nil, byteLimit: 0),
        case .empty = Reading.capture("", byteLimit: 0),
        case .retained(let blank) = Reading.capture(" ", byteLimit: .max),
        case .retained(let reading) = first,
        case .retained(let repeatReading) = Reading.capture(selection, byteLimit: .max)
    else {
        Issue.record("A full selection must distinguish absence, empty text and literal whitespace")
        return
    }
    #expect(blank.text.utf8.elementsEqual([0x20]))
    // Array equality compares the contiguous UTF-8 bytes without Unicode normalization.
    let expected = Array(selection.utf8)
    #expect(expected.count > 1_048_576)
    for retained in [reading, repeatReading] {
        let identical = Array(retained.text.utf8) == expected
        #expect(identical)
    }
}

@Test(arguments: [" ", "  \n", "é", "e\u{301}", "👩🏽‍💻", "ABC"])
func retainsExactBytesIndependently(of sample: String) {
    var source = sample
    let limit = source.utf8.count
    let result = Reading.capture(source, byteLimit: limit)
    source.replaceSubrange(source.startIndex..., with: "new output")
    guard case .retained(let reading) = result else {
        Issue.record("Exact budget rejected")
        return
    }
    #expect(reading.text.utf8.elementsEqual(sample.utf8))
    guard case .exceedsLimit = Reading.capture(sample, byteLimit: limit - 1),
        case .exceedsLimit = Reading.capture(sample, byteLimit: -1)
    else {
        Issue.record("Oversized samples must be rejected whole")
        return
    }
}
