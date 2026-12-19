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
        case .retained(let blank) = Reading.capture(" ", byteLimit: .max),
        case .retained(let reading) = first,
        case .retained(let repeatReading) = Reading.capture(selection, byteLimit: .max)
    else {
        Issue.record("A full selection must distinguish absence, empty text and literal whitespace")
        return
    }
    #expect(blank.text.utf8.elementsEqual([0x20]))
    #expect(reading.text.utf8.elementsEqual(selection.utf8))
    #expect(repeatReading.text.utf8.elementsEqual(selection.utf8))
}

@Test func distinguishesUnavailableEmptyAndOverBudget() {
    guard case .unavailable = Reading.capture(nil, byteLimit: 0),
        case .empty = Reading.capture("", byteLimit: 0),
        case .exceedsLimit = Reading.capture(" ", byteLimit: 0),
        case .exceedsLimit = Reading.capture("a", byteLimit: -1),
        case .exceedsLimit = Reading.capture("e\u{301}", byteLimit: 2)
    else {
        Issue.record("Capture must distinguish an unavailable or empty sample from a rejected one")
        return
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
    guard case .exceedsLimit = Reading.capture(sample, byteLimit: limit - 1) else {
        Issue.record("Oversized samples must be rejected whole")
        return
    }
}
