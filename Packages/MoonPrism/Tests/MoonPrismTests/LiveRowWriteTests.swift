// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveRowWriteTests {
    private let csi = "\u{1b}["

    @Test(arguments: [1, 2, 7, 37, 116, 117, 237])
    func slicedWritesFillTheMarginAndContinueIntoHistory(step: Int) throws {
        let first = String(repeating: "abCD", count: 28) + "end "
        let second = String(repeating: "next ", count: 24)
        let bytes = Array(("#" + first + second + "!#").utf8).dropFirst().dropLast()
        var session = try terminal(120, 2, history: 1, showing: "\(csi)5G")
        for start in stride(from: bytes.startIndex, to: bytes.endIndex, by: step) {
            #expect(session.receive(bytes[start...].prefix(step)).isEmpty)
        }
        session.expectOutput(
            "\(csi)6n", effects: [.reply("\(csi)2;2R")], exports: "    \(first)\(second)!\n")
        #expect(session.historyCount == 1)
        #expect(session.viewportJoins == [true, true])
        let rows = session.textRows()
        #expect(rows.map(\.text) == ["    " + first, second, "!"])
        #expect(rows.map(\.unused) == [0, 0, 119])
    }

    @Test(arguments: [0, 2])
    func reusingAnInputSliceCannotTransferSelectionToAnotherWrite(prefix: Int) throws {
        let bytes = Array(String(repeating: "abcdefgh", count: 8).utf8)[...]
        var session = try terminal(64, 1, history: 1)
        var sibling = session
        #expect(session.receive(bytes.prefix(prefix)).isEmpty)
        #expect(session.receive(bytes.dropFirst(prefix)).isEmpty)
        let original = session.document
        let start = LivePosition(row: 0, offset: 6)
        let span = try #require(original.selection(from: start, to: .init(row: 0, offset: 10)))
        #expect(sibling.receive(bytes).isEmpty)
        #expect(sibling.document.text(for: span) == "ghab")
        #expect(sibling.document.rebased(span, from: original) == nil)

        for reset in ["\r", "\r\(csi)2K"] {
            var repaint = session
            repaint.expectOutput(reset)
            #expect(repaint.receive(bytes).isEmpty)
            #expect(repaint.document.rebased(span, from: original) == nil)
        }
        #expect(session.receive(bytes).isEmpty)
        #expect(session.historyCount == 1)
        #expect(session.document.rebased(span, from: original) == span)
        #expect(session.document.text(for: span) == "ghab")
    }

    @Test(arguments: ["K", "2K"])
    func shortRewritePreservesTheClearedSnapshotAndDropsTheOldSelection(erase: String) throws {
        let bytes = Array(String(repeating: "ab", count: 500).utf8)
        var session = try terminal(1_000, 1)
        #expect(session.receive(bytes[...]).isEmpty)
        let original = session.document
        let start = LivePosition(row: 0, offset: 0)
        let span = try #require(original.selection(from: start, to: .init(row: 0, offset: 2)))
        session.expectOutput("\r\(csi)\(erase)")
        let cleared = session
        #expect(session.receive(bytes.prefix(2)).isEmpty)
        #expect(cleared.viewportContent[0].isEmpty)
        #expect(session.export() == "ab\n")
        #expect(session.document.rebased(span, from: original) == nil)
    }

    @Test
    func growingALinkedRowLeavesClearedColumnsAndGapsUnstyled() throws {
        var session = try terminal(16, 1, showing: "\u{1b}]8;;/a\u{7}ab界")
        let original = session
        session.expectOutput("\(csi)4G\u{1b}]8;;/b\u{7}XY", exports: "ab XY\n")
        let partial = session.document
        session.expectOutput("\(csi)9G Z ", exports: "ab XY    Z \n")
        let row = session.viewportContent[0]
        #expect(row.map(\.text) == ["a", "b", "", "X", "Y", "", "", "", " ", "Z", " "])
        #expect(row.allSatisfy { $0.width == 1 })
        #expect(
            row.map(\.style.hyperlink) == [
                "/a", "/a", nil, "/b", "/b", nil, nil, nil, "/b", "/b", "/b",
            ])
        #expect(partial.text(in: 0..<1)?.text == "ab XY")
        #expect(original.export() == "ab界\n")
        let saved = original.viewportContent[0]
        #expect(saved.map(\.width) == [1, 1, 2, 0])
        #expect(saved.allSatisfy { $0.style.hyperlink == "/a" })
    }
}
