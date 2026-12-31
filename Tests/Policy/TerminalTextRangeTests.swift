// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MoonRabbit

struct TerminalTextRangeTests {
    @Test
    func requireCompleteScalarsWithoutExpandingTheSelection() {
        let text = "a🐇e\u{301}\n"
        for location in 0...6 {
            for length in 0...(6 - location) {
                let range = NSRange(location: location, length: length)
                let indices = range.terminalTextRange(in: text)
                if location == 2 || NSMaxRange(range) == 2 {
                    #expect(indices == nil)
                } else {
                    let actual = indices.map { Array(text[$0].utf16) }
                    let expected = Array(text.utf16.dropFirst(location).prefix(length))
                    #expect(actual == expected)
                }
            }
        }
    }

    @Test
    func invalidCoordinatesAreUnavailable() {
        for (location, length) in [(-1, 1), (1, -1), (NSNotFound, 0), (2, Int.max), (1, 1)] {
            let range = NSRange(location: location, length: length)
            #expect(range.terminalTextRange(in: "a") == nil, "\(range)")
        }
    }
}
