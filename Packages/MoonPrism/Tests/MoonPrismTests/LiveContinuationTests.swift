// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

@testable import MoonPrism

struct LiveContinuationTests {
    @Test
    func rejoiningAPrefixRecoversEveryContinuationInItsBacking() throws {
        var cells = Array(repeating: LiveCell(text: "x"), count: 100)
        let continuations = [31, 64, 99]
        for index in continuations {
            cells[index - 1] = LiveCell(text: "界", width: 2)
            cells[index] = LiveCell(width: 0)
        }
        let source = LiveCellRun(cells)
        var prefix = source.portion(0..<20)
        prefix.prepareForHistory(mayContainWide: false)
        var suffix = source.portion(20..<100)
        suffix.prepareForHistory(mayContainWide: true)
        let joined = prefix.extend(suffix)
        try #require(joined && prefix.count == cells.count)
        for index in 1..<prefix.count {
            #expect(prefix.isContinuation(at: index) == continuations.contains(index))
        }
    }

    @Test
    func aSlicedTailChecksTheActualCellWhenContinuationBitsCollide() throws {
        let text = String(repeating: "x", count: 63) + "界" + String(repeating: "y", count: 35)
        let session = try terminal(100, 1, showing: text + "\r\nZ")
        let row = try #require(session.document.page.retained.first)
        let slice = row.portion(7..<100)
        var joined = LiveRowGrid(cells: Array(repeating: LiveCell(text: "a"), count: 3))
        joined.append(slice)
        // All three backing positions test the same bit. Only 64 continues 界.
        for index in [32, 64, 96] {
            let local = index - 7
            let cut = index == 64 ? local - 1 : local
            #expect(slice.cut(at: local) == cut)
            #expect(joined.cut(at: 3 + local) == 3 + cut)
        }
    }

    @Test
    func editingARestoredRowMovesItsWideCutWithoutChangingTheSnapshot() throws {
        let text = String(repeating: "a", count: 31) + "界" + String(repeating: "z", count: 31)
        var session = try terminal(64, 1, showing: text + "\r\nZ")
        let before = session.document
        try #require(session.resize(try liveSize(64, 2)))
        session.expectOutput("\u{1b}[1;32Hbc\u{1b}[1;49H界")
        try #require(session.resize(try liveSize(64, 1)))
        let edited = try #require(session.document.page.retained.first)
        let original = try #require(before.page.retained.first)
        #expect(edited.cut(at: 32) == 32 && edited.cut(at: 49) == 48)
        #expect(original.cut(at: 32) == 31 && original.cut(at: 49) == 49)
        try #require(session.resize(try liveSize(49, 1)))
        #expect(session.textRows()[0].unused == 1)
        #expect(session.textRows()[1].text == "界" + String(repeating: "z", count: 14))
    }
}
