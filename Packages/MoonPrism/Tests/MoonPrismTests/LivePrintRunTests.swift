// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LivePrintRunTests {
    private let csi = "\u{1b}["

    @Test
    func oneByteSlicesRespectTheParserBeforePrintingGraphics() throws {
        var session = try terminal(8, 1)
        let bytes = Array("#\u{1b}(0\u{1b}]2;q\u{7}q\u{1b}[6n#".utf8)
        let effects = bytes.indices.dropFirst().dropLast().flatMap { index in
            session.receive(bytes[index...index])
        }
        #expect(effects == [.title("q"), .reply(csi + "1;2R")])
        #expect(session.receive([0xf0, 0x9f]).isEmpty)
        var branch = session
        #expect(session.receive([0x71]).isEmpty)
        #expect(session.export() == "─�─\n")
        #expect(branch.receive([0x98, 0x80]).isEmpty)
        #expect(branch.receive([0x7f]).isEmpty)
        #expect(branch.export() == "─😀\n")
    }

    @Test
    func theLastGlyphCanStillCombineAndWrapAfterAReport() throws {
        let link = "https://example.org"
        let style = "\u{1b}]8;;\(link)\u{7}\(csi)31m"
        let query = csi + "6n"
        let prefix = style + "ABC DEFe" + query
        let bytes = Array((prefix + "\u{301}" + query + "I").utf8)
        let reply = LiveEffect.reply(csi + "2;4R")
        let ends = [prefix.utf8.count, bytes.count - 1]
        for cut in 0...bytes.count {
            var session = try terminal(4, 2, history: 1)
            let due = ends.filter { $0 <= cut }.count
            #expect(session.receive(bytes[..<cut]) == Array(repeating: reply, count: due))
            #expect(session.receive(bytes[cut...]) == Array(repeating: reply, count: 2 - due))
            #expect(session.historyCount == 1)
            #expect(session.viewportJoins == [true, true])
            #expect(session.export().utf8.elementsEqual("ABC DEFe\u{301}I\n".utf8))
            let cells = session.viewport()
            #expect(cells[0][3].text.utf8.elementsEqual("e\u{301}".utf8))
            #expect(cells[0][0].style.hyperlink == link)
            #expect(cells[1][0].style.foreground == .indexed(1))
        }
    }

    @Test
    func overwritingBothWideEdgesClearsEachStraddlingGlyph() throws {
        let original = try terminal(10, 2, showing: "界界界")
        var branch = original
        branch.expectOutput("\r\(csi)2GABCD", exports: " ABCD\n\n")
        #expect(branch.viewportContent[0].map(\.text) == ["", "A", "B", "C", "D"])
        branch.expectOutput("\(csi)9G ~", exports: " ABCD    ~\n\n")
        #expect(branch.viewport()[0][7...9].map(\.text) == ["", " ", "~"])
        #expect(original.export() == "界界界\n\n")
    }

    @Test
    func printableBytesCannotEscapeAnUnfinishedInstructionOrScalar() throws {
        var session = try terminal(12, 2, showing: "\u{1b}]2;partial ")
        let tail = "title\u{7}\u{1b}Phidden\r\ntext\u{1b}\\\(csi)?"
        session.expectOutput(tail, effects: [.title("partial title")])
        session.expectOutput("25lOK\u{7f}!")
        #expect(session.cursor == nil)
        #expect(session.receive([0xf0, 0x9f]).isEmpty)
        session.expectOutput("TAIL", exports: "OK!�TAIL\n\n")
    }

    @Test
    func bulkAndSingleByteWritesAgreeAcrossEditsAndScrolling() throws {
        let start = try terminal(5, 2, history: 2, showing: "before\r\nnow")
        let replace = "\(csi)?7lABCDE123\(csi)?7h"
        let insert = "\r\(csi)4hXY\(csi)4l"
        let paint = "\(csi)8msecret\(csi)0m:a1\u{fe0f}\u{20e3}tail"
        let alternate = "\(csi)?1049hmore text\(csi)?1049l"
        var bulk = start
        var individual = start
        bulk.scroll(by: 1)
        individual.scroll(by: 1)
        for part in [replace, insert, paint, alternate, "\r\n0123456789\(csi)6n"] {
            let replies = part.utf8.flatMap { individual.receive([$0]) }
            #expect(bulk.read(part) == replies)
            #expect(bulk.viewport() == individual.viewport())
            #expect(bulk.viewportJoins == individual.viewportJoins)
            #expect(bulk.scrolledBack == individual.scrolledBack)
            #expect(bulk.historyCount == individual.historyCount)
            #expect(bulk.export().utf8.elementsEqual(individual.export().utf8))
        }
    }
}
