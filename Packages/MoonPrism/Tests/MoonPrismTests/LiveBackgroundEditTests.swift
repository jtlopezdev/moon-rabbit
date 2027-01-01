// Copyright (c) 2027 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveBackgroundEditTests {
    private let csi = "\u{1b}["
    private let blue = LiveColor.indexed(4)
    private let red = LiveColor.indexed(1)

    @Test
    func recoloringOnlyPaddingKeepsTheOriginalSelection() throws {
        let original = try terminal(8, 1, showing: "A")
        let start = LivePosition(row: 0, offset: 0)
        let selection = try #require(
            original.document.selection(from: start, to: .init(row: 0, offset: 1)))
        var session = original
        for color in ["44", "41", "49"] {
            session.expectOutput("\(csi)\(color)m\(csi)K", exports: "A\n")
            #expect(session.document.rebased(selection, from: original.document) == selection)
            #expect(session.sharesViewportRows(0..<1, with: original))
        }
        session.expectOutput("\(csi)44m\(csi)2@\(csi)P")
        #expect(session.document.rebased(selection, from: original.document) == selection)
        session.expectOutput("\rA", exports: "A\n")
        #expect(session.document.rebased(selection, from: original.document) == nil)
    }

    @Test
    func aHiddenSuffixIsDiscardedWithoutPaintingNewHiddenCells() throws {
        var session = try terminal(8, 1, showing: "\(csi)?1049hABCDEFGH")
        try #require(session.resize(try liveSize(4, 1)))
        session.expectOutput("\(csi)2G\(csi)44m\(csi)K", exports: "A\n")
        try #require(session.resize(try liveSize(8, 1)))
        #expect(session.viewportBackgrounds.map(\.columns) == [1..<4])
        #expect(
            session.viewport()[0].map(\.style.background) == [
                nil, blue, blue, blue, nil, nil, nil, nil,
            ])
    }

    @Test(arguments: [false, true])
    func wideningAfterAnOverwriteAgreesForLiveAndRetainedRows(retained: Bool) throws {
        var session = try terminal(8, 1, history: 10, showing: "A\(csi)44m\(csi)K\(csi)m")
        try #require(session.resize(try liveSize(3, 1)))
        session.expectOutput("BCD", exports: "ABCD\n")
        if retained { session.expectOutput("\r\nE") }
        try #require(session.resize(try liveSize(8, 1)))
        session.scroll(by: .max)
        #expect(session.viewportContent[0].map(\.text) == ["A", "B", "C", "D"])
        #expect(session.viewportBackgrounds.isEmpty)
    }

    @Test
    func insertionAndDeletionMovePaddingWithItsColor() throws {
        var session = try terminal(8, 1, showing: "ABC\(csi)44m\(csi)K\(csi)41m")
        session.expectOutput("\(csi)2G\(csi)2@", exports: "A  BC\n")
        #expect(
            session.viewport()[0].map(\.style.background) == [
                nil, red, red, nil, nil, blue, blue, blue,
            ])
        session.expectOutput("\(csi)3P", exports: "AC\n")
        #expect(
            session.viewport()[0].map(\.style.background) == [
                nil, nil, blue, blue, blue, red, red, red,
            ])
        session.expectOutput("\(csi)4G\(csi)2@", exports: "AC\n")
        #expect(
            session.viewport()[0].map(\.style.background) == [
                nil, nil, blue, red, red, blue, blue, red,
            ])
        session.expectOutput("\(csi)49m\(csi)4P", exports: "AC\n")
        #expect(
            session.viewport()[0].map(\.style.background) == [
                nil, nil, blue, red, nil, nil, nil, nil,
            ])
    }

    @Test
    func scrollingAndLineEditsUseOnlyTheBackgroundForNewRows() throws {
        let parent = try terminal(4, 2, showing: "A\r\nB\(csi)1;7;44m")
        for command in ["\n", "\u{1b}D", "\u{1b}E", "\(csi)S", "\(csi)H\(csi)M"] {
            var session = parent
            session.expectOutput(command)
            #expect(session.viewport()[0][0].text == "B")
            #expect(
                session.viewport()[1].allSatisfy { $0.text.isEmpty && $0.style.background == blue })
            #expect(session.viewportBackgrounds.map(\.row) == [1])
        }
        for command in ["\u{1b}M", "\(csi)T", "\(csi)L"] {
            var session = parent
            session.expectOutput("\(csi)H" + command)
            #expect(session.viewport()[1][0].text == "A")
            #expect(
                session.viewport()[0].allSatisfy { $0.text.isEmpty && $0.style.background == blue })
            #expect(session.viewportBackgrounds.map(\.row) == [0])
        }
    }

    @Test(arguments: [1, 2, 64])
    func aSoftWrapScrollFillsOnlyTheUnwrittenTail(step: Int) throws {
        let bytes = Array("abcd\(csi)44me\(csi)m".utf8)
        var session = try terminal(4, 1, history: 1)
        for start in stride(from: 0, to: bytes.count, by: step) {
            #expect(session.receive(bytes[start...].prefix(step)).isEmpty)
        }
        #expect(session.export() == "abcde\n")
        #expect(session.viewportBackgrounds.map(\.columns) == [1..<4])
        #expect(session.viewport()[0].allSatisfy { $0.style.background == blue })
    }

    @Test
    func deletionThroughAWideGlyphAndWideningAClusterPaintTheVacatedColumn() throws {
        var session = try terminal(5, 1, showing: "A界B")
        session.expectOutput("\(csi)3G\(csi)44m\(csi)P", exports: "A B\n")
        #expect(session.viewport()[0].map(\.style.background) == [nil, blue, nil, nil, blue])
        var emoji = try terminal(4, 2, showing: "\(csi)44m\(csi)2Jabc❤")
        emoji.expectOutput("\u{fe0f}", exports: "abc❤️\n")
        #expect(emoji.viewport()[0][3].style.background == blue)
        #expect(emoji.viewportContent[0].count == 3)
    }

    @Test
    func untouchedRowsKeepTheirPaintBoundsWithoutGrowingHistory() throws {
        var session = try terminal(8, 2, history: 1, showing: "\(csi)44m\(csi)2JA")
        try #require(session.resize(try liveSize(3, 2)))
        #expect(session.viewportBackgrounds.map(\.columns) == [1..<3, 0..<3])
        try #require(session.resize(try liveSize(10, 2)))
        #expect(session.viewportBackgrounds.map(\.columns) == [1..<8, 0..<8])
        #expect(session.historyCount == 0)
    }

    @Test(arguments: ["X", "X\r"])
    func overwritingOneWideHalfKeepsTheErasedHalfPainted(input: String) throws {
        var session = try terminal(4, 1, showing: "\(csi)44m\(csi)2J界\r")
        session.expectOutput(input, exports: "X\n")
        #expect(session.viewportBackgrounds.map(\.columns) == [1..<4])
        #expect(session.viewport()[0].allSatisfy { $0.style.background == blue })
    }
}
