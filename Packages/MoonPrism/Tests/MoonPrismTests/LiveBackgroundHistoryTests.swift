// Copyright (c) 2027 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveBackgroundHistoryTests {
    private let csi = "\u{1b}["
    private let blue = LiveColor.indexed(4)

    @Test
    func aSingleInsertAtTheRightEdgeCanSplitMergeAndDisappearOnOneBranch() throws {
        let white = LiveColor.rgb(255, 255, 255)
        let paint = "\(csi)48;2;255;255;255m"
        let original = try terminal(1_000, 1, showing: "\(csi)999G\(paint)\(csi)2@")
        var session = original
        session.expectOutput("\(csi)1000G\(csi)48;5;255m\(csi)X", exports: "")
        #expect(session.viewportBackgrounds.map(\.columns) == [998..<999, 999..<1_000])
        #expect(session.viewportBackgrounds.map(\.color) == [white, .indexed(255)])
        session.expectOutput("\(paint)\(csi)X")
        #expect(session.viewportBackgrounds.map(\.columns) == [998..<1_000])
        #expect(session.viewportBackgrounds.map(\.color) == [white])
        session.expectOutput("\(csi)999G\(csi)49m\(csi)K", exports: "")
        #expect(session.viewportBackgrounds.isEmpty)
        #expect(original.viewportBackgrounds.map(\.columns) == [998..<1_000])
        #expect(original.viewport()[0].suffix(2).map(\.style.background) == [white, white])
    }

    @Test(arguments: [1, 128])
    func consecutiveScrollsKeepTheirOwnBackgroundAfterAFullWidthWrite(step: Int) throws {
        var session = try terminal(4, 1, history: 3)
        let text = "A\(csi)40m\r\n\(csi)mB\(csi)48;2;0;0;0m\r\n\(csi)mC"
        let bytes = Array((text + "\(csi)44m\r\n\(csi)mDEFG").utf8)
        for offset in stride(from: 0, to: bytes.count, by: step) {
            #expect(session.receive(bytes[offset...].prefix(step)).isEmpty)
        }
        #expect(session.viewportBackgrounds.isEmpty)
        #expect(session.viewport()[0].allSatisfy { $0.style.background == nil })
        try #require(session.resize(try liveSize(6, 4)))
        #expect(session.viewportBackgrounds.map(\.row) == [1, 2])
        #expect(session.viewportBackgrounds.map(\.columns) == [1..<4, 1..<4])
        #expect(session.viewportBackgrounds.map(\.color) == [.indexed(0), .rgb(0, 0, 0)])
        #expect(session.export() == "A\nB\nC\nDEFG\n")
    }

    @Test
    func partialScrollPaintsOnlyInsideTheRegionAndNeverAddsHistory() throws {
        var session = try terminal(5, 4, history: 3, showing: "A\r\nB\r\nC\r\nD")
        session.expectOutput("\(csi)2;3r\(csi)44m\(csi)S")
        #expect(session.visible == ["A", "C", "", "D"])
        #expect(session.viewportBackgrounds.map(\.row) == [2])
        #expect(session.historyCount == 0)
        session.expectOutput("\(csi)41m\(csi)999T")
        #expect(session.visible == ["A", "", "", "D"])
        #expect(session.viewportBackgrounds.map(\.row) == [1, 2])
        #expect(session.viewportBackgrounds.map(\.color) == [.indexed(1), .indexed(1)])
        #expect(session.historyCount == 0)
    }

    @Test
    func scrollingPastTheHistoryLimitKeepsTheNewestColorsAndSelection() throws {
        let lines = "A\(csi)41m\(csi)K\r\nB\(csi)42m\(csi)K\r\nC\(csi)44m\(csi)K\r\nD"
        let original = try terminal(5, 4, history: 2, showing: lines)
        let start = LivePosition(row: 2, offset: 0)
        let span = try #require(
            original.document.selection(from: start, to: .init(row: 2, offset: 1)))
        for scroll in ["\(csi)3S", String(repeating: "\(csi)S", count: 3)] {
            var session = original
            session.expectOutput(scroll)
            session.scroll(by: .max)
            #expect(session.visible == ["B", "C", "D", ""])
            #expect(session.viewportBackgrounds.map(\.row) == [0, 1, 3])
            #expect(session.viewportBackgrounds.map(\.color) == [.indexed(2), blue, blue])
            #expect(session.viewportBackgrounds.map(\.columns) == [1..<5, 1..<5, 0..<5])
            let moved = try #require(session.document.rebased(span, from: original.document))
            #expect(moved.rows == 1..<2)
            #expect(session.document.text(for: moved) == "C")
        }
    }

    @Test
    func extendingTheSecondRunCoalescesOnlyItsMatchingNeighbor() throws {
        var session = try terminal(8, 1, showing: "A\(csi)44m\(csi)K\(csi)4G\(csi)41m\(csi)2X")
        session.expectOutput("\(csi)6G\(csi)X", exports: "A\n")
        #expect(session.viewportBackgrounds.map(\.columns) == [1..<3, 3..<6, 6..<8])
        #expect(session.viewportBackgrounds.map(\.color) == [blue, .indexed(1), blue])
    }

    @Test
    func coveringAllPaintBeforeScrollingKeepsThePromptInHistory() throws {
        let prompt = "\(csi)44m\(csi)2J\(csi)m\u{1b}]133;P\u{7}ABCD"
        var session = try terminal(4, 1, history: 1, showing: prompt)
        session.expectOutput("\r\n\u{1b}]133;C\u{7}\u{1b}]133;D;7\u{7}X")
        #expect(session.commands.map(\.status) == [7])
        try #require(session.resize(try liveSize(6, 2)))
        #expect(session.viewportBackgrounds.isEmpty)
        #expect(session.visible == ["ABCD", "X"])
        #expect(session.commands.map(\.row) == [0])
        #expect(session.commands.map(\.status) == [7])
    }

    @Test
    func completingAPromptInHistoryPreservesSplitPaintAndSelectedTextAcrossReflow() throws {
        let prompt = "\(csi)44m\(csi)2J\(csi)mabcd\u{1b}]133;P\u{7}e"
        let original = try terminal(8, 1, history: 4, showing: prompt)
        let start = LivePosition(row: 0, offset: 3)
        let span = try #require(
            original.document.selection(from: start, to: .init(row: 0, offset: 5)))
        var session = original
        session.expectOutput("\(csi)7G\(csi)41m\(csi)X\(csi)m")
        session.expectOutput("\r\n\u{1b}]133;C\u{7}Z\r\n\u{1b}]133;D;7\u{7}!")
        #expect(session.document.rebased(span, from: original.document) == span)
        var selections = [span]
        try #require(session.resize(try liveSize(4, 2), preserving: &selections))
        session.scroll(by: .max)
        #expect(session.visible == ["abcd", "e"])
        #expect(session.viewportBackgrounds.map(\.row) == [1, 1, 1])
        #expect(session.viewportBackgrounds.map(\.columns) == [1..<2, 2..<3, 3..<4])
        #expect(session.viewportBackgrounds.map(\.color) == [blue, .indexed(1), blue])
        let command = try #require(session.commands.first)
        #expect(command.row == 1 && command.column == 0 && command.status == 7)
        #expect(command.outputRows == 2..<3)
        let moved = try #require(selections.first)
        #expect(session.document.text(for: moved) == "de")
        #expect(original.commands.first?.completed == false)
        #expect(original.viewportBackgrounds.map(\.columns) == [5..<8])
    }
}
