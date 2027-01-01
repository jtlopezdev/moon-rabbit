// Copyright (c) 2027 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveScalarIngestionTests {
    @Test
    func anInterruptingBackspaceActsOnTheReplacementBeforeTheNextWrite() throws {
        let bytes: [UInt8] = [65, 0xf0, 0x9f, 8, 88]
        for cut in 0...bytes.count {
            var session = try terminal(8, 1)
            #expect(session.receive(bytes[..<cut]).isEmpty)
            if cut == 4 {
                #expect(session.export() == "A�\n")
                #expect(session.cursor?.column == 1)
            }
            #expect(session.receive(bytes[cut...]).isEmpty)
            session.expectOutput("\u{1b}[6n", effects: [.reply("\u{1b}[1;3R")], exports: "AX\n")
        }
    }

    @Test(arguments: [1, 2, 3, 7, 64])
    func slicedInputKeepsAdjacentClustersDistinct(step: Int) throws {
        let glyphs = [
            "A", "λ", "e\u{301}", "か\u{3099}", "\u{1100}\u{1161}\u{11a8}",
            "🇯🇵", "🇺🇸", "👩🏽‍💻", "界", "𠀀", "!",
        ]
        let text = glyphs.joined()
        let bytes = Array(("#" + text + "#").utf8).dropFirst().dropLast()
        var session = try terminal(20, 1)
        for index in stride(from: bytes.startIndex, to: bytes.endIndex, by: step) {
            #expect(session.receive(bytes[index...].prefix(step)).isEmpty)
        }
        session.expectOutput("\u{1b}[6n", effects: [.reply("\u{1b}[1;19R")])
        let row = session.viewportContent[0]
        #expect(row.map(\.width) == [1, 1, 1, 2, 0, 2, 0, 2, 0, 2, 0, 2, 0, 2, 0, 2, 0, 1])
        #expect(row.filter { $0.width > 0 }.map(\.text) == glyphs)
        #expect(session.export().utf8.elementsEqual((text + "\n").utf8))
    }

    @Test
    func aSplitSelectorCanChangeThePendingWrapOnOnlyOneBranch() throws {
        var emoji = try terminal(5, 1, history: 1, showing: "abcd❤")
        // U+FE0E and U+FE0F share the first two bytes.
        #expect(emoji.receive([0xef, 0xb8]).isEmpty)
        let original = emoji.document
        var text = emoji
        #expect(emoji.receive([0x8f]).isEmpty)
        #expect(text.receive([0x8e]).isEmpty)
        emoji.expectOutput("\u{1b}[6n", effects: [.reply("\u{1b}[1;3R")], exports: "abcd❤️\n")
        text.expectOutput("\u{1b}[6n", effects: [.reply("\u{1b}[1;5R")], exports: "abcd❤\u{fe0e}\n")
        #expect(emoji.historyCount == 1 && emoji.viewportJoins == [true])
        #expect(emoji.viewportContent[0].map(\.width) == [2, 0])
        #expect(text.historyCount == 0 && text.viewportContent[0].last?.width == 1)
        emoji.expectOutput("!", exports: "abcd❤️!\n")
        text.expectOutput("!", exports: "abcd❤\u{fe0e}!\n")
        #expect(emoji.historyCount == 1 && emoji.viewportJoins == [true])
        #expect(text.historyCount == 1 && text.viewportJoins == [true])
        #expect(original.text(in: 0..<1)?.text == "abcd❤")
    }

    @Test
    func singleByteWritesKeepTheSelectedEndOfAFullRowThroughReflow() throws {
        let line = String(repeating: "abcd", count: 249) + "λ界z"
        var session = try terminal(1_000, 1, history: 2)
        for byte in line.utf8 {
            #expect(session.receive([byte]).isEmpty)
        }
        let original = session.document
        let start = LivePosition(row: 0, offset: 996)
        let span = try #require(original.selection(from: start, to: .init(row: 0, offset: 999)))
        session.expectOutput("!", exports: line + "!\n")
        #expect(session.historyCount == 1)
        #expect(session.document.rebased(span, from: original) == span)
        var spans = [span]
        try #require(session.resize(try liveSize(998, 1), preserving: &spans))
        let moved = try #require(spans.first)
        #expect(moved.first == start && moved.last == LivePosition(row: 1, offset: 2))
        #expect(session.document.text(for: moved) == "λ界z")
        try #require(session.resize(try liveSize(1_000, 1), preserving: &spans))
        #expect(spans == [span])
        #expect(session.export() == line + "!\n")
        #expect(original.text(in: 0..<1)?.text == line)
    }
}
