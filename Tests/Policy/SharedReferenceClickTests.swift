// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MoonRabbit

struct SharedReferenceClickTests {
    private typealias Click = SharedReferenceClick
    private let first = "MR7A31BFC0"
    private let second = "MR3E612BC4"

    @Test
    func aSingleAddressUsesTheExistingResolver() {
        for word in [first, first + ":1", "(\(first):2).", "(\(first):17),", "[\(first):1–2]"] {
            #expect(Click.neighbor(for: word) == nil)
            #expect(Click.target(word, beside: nil) == .single(word))
            #expect(Click.single(word).id == first)
        }
        #expect(Click.incomplete(id: second).id == second)
        #expect(Click.pair(chosen: first + ":1", other: second + ":2").id == first)
        for other in ["", "line", "17", "prefix" + first, "27).", "1-2", "2x"] {
            #expect(Click.target(other, beside: nil) == nil)
        }
    }

    @Test
    func twoCompleteAddressesRetainWhichOneWasClicked() {
        let start = first + ":12"
        let end = second + ":30–32"
        let leading = "(\(start),"
        let trailing = "\(end))."
        #expect(Click.neighbor(for: leading) == .next)
        #expect(Click.neighbor(for: trailing) == .previous)
        #expect(Click.target(leading, beside: trailing) == .pair(chosen: start, other: end))
        #expect(Click.target(trailing, beside: leading) == .pair(chosen: end, other: start))
        #expect(Click.target(end + ")", beside: leading) == .pair(chosen: end, other: start))
        #expect(Click.target(leading, beside: nil) == .incomplete(id: first))
        #expect(Click.target(trailing, beside: nil) == .incomplete(id: second))
    }

    @Test
    func rejectShorthandAndMalformedNeighbors() {
        for other in ["30-32).", ":30-32)", second + ")", second + ":3,)", second + ":5,,"] {
            #expect(Click.target("(\(first):12,", beside: other) == .incomplete(id: first))
        }
        #expect(Click.target("(MRbad,", beside: second + ":3)") == nil)
        #expect(Click.target("MR1:3)", beside: "(\(first):1,") == nil)
        #expect(Click.target("20-", beside: nil) == nil)
    }

    @Test
    func onlyDeliberateSelectionMayJoinAHardBreak() {
        let start = "(\(first):20-"
        let last = "27)."
        #expect(Click.neighbor(for: last) == .previousRow)
        #expect(Click.target(last, beside: start) == .incomplete(id: first))
        #expect(Click.target(start, beside: nil) == .incomplete(id: first))
        #expect(Click.target("27", beside: "time") == nil)
        #expect(Click.target("27)", beside: first + ":20") == nil)
        #expect(SharedCitation.proseToken(start + "\n  " + last) == first + ":20-27")
    }
}
