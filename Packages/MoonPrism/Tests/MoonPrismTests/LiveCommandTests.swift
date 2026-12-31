// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveCommandTests {
    private let escape = "\u{1b}"
    private let csi = "\u{1b}["

    @Test
    func movementAndReportsUseCurrentGeometry() throws {
        var shell = try terminal(12, 4, history: 2)
        shell.expectOutput("\(csi)3;2H\tA\u{8}B\rC", exports: "\n\nC       B\n\n")
        shell.read("\(csi)1A\(csi)6G\(csi)2C\(csi)D")
        shell.expectOutput("\(csi)6n", effects: [.reply("\(csi)2;7R")])
        shell.read("\(csi)E\(csi)7d\(csi)1F\(csi)2a")
        shell.expectOutput("\(csi)?6n", effects: [.reply("\(csi)?3;3R")])
        let reports = shell.read("\(csi)5n\(csi)c\(csi)18t")
        #expect(reports == ["0n", "?1;2c", "8;4;12t"].map { .reply(csi + $0) })
        shell.expectOutput("\(csi)4n\(csi)>0c\(csi)8;1;1t\(csi)?88n\(csi)9q")
    }

    @Test
    func editingAndInsertModeChangeTheNextPrint() throws {
        var value = try terminal(6, 2, history: 2)
        value.expectOutput("abcd\r\(csi)4hX\(csi)4l\(csi)P", exports: "Xbcd\n\n")
        value.expectOutput("\(csi)@z\(csi)2X", exports: "Xz  d\n\n")
        value.expectOutput("\(csi)K", exports: "Xz\n\n")
        value.expectOutput("\(csi)2J\(csi)H\(csi)?7lABCDEFG", exports: "ABCDEG\n\n")
        value.expectOutput("\(csi)?7h!!", exports: "ABCDE!!\n")
    }

    @Test
    func editsPreserveRowsOutsideTheScrollingRegion() throws {
        var value = try terminal(4, 4, history: 2, showing: "A\r\nB\r\nC\r\nD\(csi)2;2r\(csi)2;5r")
        #expect(value.cursor?.row == 3 && value.cursor?.column == 1)
        value.read("\(csi)2;3r")
        #expect(value.cursor?.row == 0 && value.cursor?.column == 0)
        value.read("\(csi)?6h")
        #expect(value.cursor?.row == 1 && value.cursor?.column == 0)
        value.expectOutput("\(csi)6n", effects: [.reply("\(csi)1;1R")])
        value.expectOutput("\(csi)M", exports: "A\nC\n\nD\n")
        value.expectOutput("\(csi)L", exports: "A\n\nC\nD\n")
        for (move, row) in [("9B", 2), ("9B", 2), ("9A", 1), ("9A", 1)] {
            value.read(csi + move)
            #expect(value.cursor?.row == row, "After \(move)")
        }
        value.expectOutput("\(csi)S\(csi)T\(csi)3;1r\(csi)3;1H\(escape)D", exports: "A\nC\n\nD\n")
        value.expectOutput("\(csi)H\(escape)M\(csi)?6l\(csi)r", exports: "A\n\nC\nD\n")
        #expect(value.historyCount == 0)
        value.expectOutput("\(csi)3G\(escape)E*\(escape)D", exports: "A\n*\nC\nD\n")
        #expect(value.cursor?.row == 2 && value.cursor?.column == 1)
    }

    @Test
    func saveRestoreAndModesAreOrdered() throws {
        var shell = try terminal(
            12, 4, history: 2, showing: "X\(csi)31m\(escape)7\(csi)0m\(csi)4;1H\(escape)8Y")
        #expect(shell.viewport()[0][1].style.foreground == .indexed(1))
        shell.read("\(csi)?1;25;2004h\(csi)?1048h\(csi)2;2H\(csi)?1048l")
        #expect(shell.applicationCursor && shell.bracketedPaste)
        shell.read("\(csi)s\(csi)4;4H\(csi)uZ\(csi)?25l")
        #expect(shell.cursor == nil)
        #expect(shell.export() == "XYZ\n\n\n\n")
        shell.read("\(csi)?25h\(csi)?77h\(csi)?88l")
        #expect(shell.cursor?.column == 3)
        shell.read("\(csi)?1049h\(csi)32mA\(csi)?1049lB")
        #expect(shell.viewport()[0][3].style.foreground == .indexed(1))
        shell.read("\(escape)c")
        #expect(!shell.applicationCursor && !shell.bracketedPaste)
        #expect(shell.cursor?.row == 0)
        #expect(shell.export() == "\n\n\n\n")
    }

    @Test
    func alternateRetainsInvisibleColumnsAndIsolatesHistory() throws {
        var left = try terminal(6, 2, history: 2, showing: "one\r\ntwo\r\nthree\(csi)?1049h")
        var right = left
        left.read("ABCDEFG")
        right.read("ABXYZZG")
        let narrow = try liveSize(2, 2)
        let wide = left.size
        _ = left.resize(narrow)
        _ = right.resize(narrow)
        #expect(left.viewport() == right.viewport())
        #expect(left.export() == "ABCDEFG\n")
        #expect(right.export() == "ABXYZZG\n")
        #expect(left.alternate && left.historyCount == 0)
        _ = left.resize(wide)
        #expect(left.viewport()[0].map(\.text).joined() == "ABCDEF")
        left.read("\(csi)?1049h\(csi)?1049l")
        // Seven physical rows at width two must fit two live and two retained.
        // The last column of "two" and all three rows of "three" survive.
        #expect(left.export() == "o\nthree\n")
        #expect(left.historyCount == 0)
        left.expectOutput("\(csi)?47h", exports: "ABCDEFG\n")
        left.expectOutput("\(csi)?1047l\(csi)?47h", exports: "\n\n")
    }

    @Test
    func hiddenPageNeedsFiveHistoryRowsToSurviveTheSameResize() throws {
        var child = try terminal(6, 2, history: 5)
        let wide = child.size
        let narrow = try liveSize(2, 2)
        child.read("one\r\ntwo\r\nthree\(csi)?1049hABXYZZG")
        _ = child.resize(narrow)
        var branch = child
        branch.read("\(csi)?1049l")
        #expect(branch.historyCount == 5)
        #expect(branch.export() == "one\ntwo\nthree\n")
        _ = child.resize(wide)
        child.expectOutput("\(csi)?1049l", exports: branch.export())
        #expect(child.historyCount == 1)
    }

    @Test
    func historyStaysAnchoredAndDoesNotFollowReports() throws {
        var value = try terminal(4, 2, history: 2, showing: "A\r\nB\r\nC")
        value.scroll(by: .max)
        let reading = value.viewport()
        #expect(value.scrolledBack == 1 && value.cursor == nil)
        value.read("\r\nD\(csi)6n")
        #expect(value.viewport() == reading)
        value.read("\r\nE")
        #expect(value.viewport()[0][0].text == "B")
        #expect(value.input([]) == nil)
        #expect(value.scrolledBack == 2)
        _ = value.input([13])
        #expect(value.scrolledBack == 0 && value.cursor != nil)
        value.scroll(by: .max)
        value.clearHistory()
        #expect(value.historyCount == 0 && value.scrolledBack == 0)
        #expect(value.export() == "D\nE\n")
    }
}

extension LiveCommandTests {
    @Test
    func effectsAreLimitedToExplicitHostRequests() throws {
        var shell = try terminal(12, 4, history: 2)
        let osc = escape + "]"
        let result = shell.read(
            osc + "999;c;?\u{7}" + osc + "7501;state=done\u{7}" + osc + "2;ok\u{7}")
        #expect(result == [.report(code: 7501, text: "state=done"), .title("ok")])
        #expect(shell.export() == "\n\n\n\n")
        shell.expectOutput("\(csi)8msecret\(csi)0m\(escape)=\u{e}", exports: "      \n\n\n\n")
    }

    @Test
    func clipboardReportsLeaveConsentToTheHostAndDoNotBlockTheNextQuery() throws {
        let osc = escape + "]52;"
        let stream = osc + "p;?\(escape)\\\(csi)6n" + osc + "c;dGV4dA==\u{7}"
        let bytes = Array(stream.utf8)
        for cut in 0...bytes.count {
            var shell = try terminal(12, 4, history: 2)
            let before = shell.receive(bytes[..<cut])
            let after = shell.receive(bytes[cut...])
            #expect(
                before + after == [
                    .report(code: 52, text: "p;?"), .reply("\(csi)1;1R"),
                    .report(code: 52, text: "c;dGV4dA=="),
                ])
        }
        var shell = try terminal(12, 4, history: 2, showing: osc + "p;?\n\u{7}")
        shell.expectOutput(
            osc + "c;" + String(repeating: "A", count: 4092) + "\u{7}", exports: "\n\n\n\n")
    }

    @Test
    func geometryAndFinalUTF8RespectTheLifecycle() throws {
        #expect(LiveSize(columns: 1, rows: 1) == nil)
        #expect(LiveSize(columns: 2, rows: 501) == nil)
        var shell = try terminal(12, 4, history: 2)
        let same = shell.size
        let next = try liveSize(6, 2)
        #expect(shell.resize(same) == false)
        _ = shell.receive([0xe4])
        _ = shell.resize(next)
        _ = shell.receive([0xb8, 0x96, 0xe4])
        _ = shell.end(.exited(nil))
        #expect(shell.export() == "世�\n\n")
        _ = shell.close()
        #expect(shell.resize(same) == false)
    }

    @Test
    func liveWidthChangeUsesTheTrailingBlankRow() throws {
        var parent = try terminal(3, 2, history: 0)
        parent.expectOutput("abc\(csi)6n", effects: [.reply("\(csi)1;3R")])
        var branch = parent
        #expect(branch.resize(try liveSize(2, 2)) == true)
        #expect(branch.export() == "abc\n" && branch.historyCount == 0)
        branch.expectOutput("X\(csi)6n", effects: [.reply("\(csi)2;2R")])
        #expect(Array(branch.export().utf8) == Array("abcX\n".utf8))
        #expect(parent.export() == "abc\n\n" && parent.historyCount == 0)
        parent.expectOutput("\(csi)6n", effects: [.reply("\(csi)1;3R")])
    }

    @Test(arguments: [1, 2, 3, 4], [false, true])
    func savedAndCurrentColumnsStraddleTheWideGlyphCut(column: Int, hidden: Bool) throws {
        var parent = try terminal(4, 2, history: 2)
        let positions = ["1;1R", "2;1R", "2;2R", "2;2R"]
        parent.expectOutput("a\(csi)31m界\(csi)\(column)G\(escape)7")
        parent.expectOutput("\(csi)\(5 - column)G")
        var branch = parent
        if hidden { branch.expectOutput("\(csi)?1049hALT") }
        #expect(branch.resize(try liveSize(2, 2)) == true)
        if hidden { branch.expectOutput("\(csi)?1049l") }
        let current = Array((csi + positions[4 - column]).utf8)
        let saved = Array((csi + positions[column - 1]).utf8)
        branch.expectOutput("\(csi)6n", effects: [.reply(current)])
        branch.expectOutput("\(escape)8\(csi)6n", effects: [.reply(saved)], exports: "a界\n")
        branch.expectOutput("X")
        let replacements = ["X界\n", "aX\n", "a X\n", "a界X\n"]
        #expect(branch.export() == replacements[column - 1])
        parent.expectOutput(
            "\(escape)8\(csi)6n", effects: [.reply("\(csi)1;\(column)R")], exports: "a界\n\n")
    }
}
