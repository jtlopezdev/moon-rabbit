// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LiveCommandTests {
    private let escape = "\u{1b}"
    private let csi = "\u{1b}["

    private func child(_ columns: Int = 12, _ rows: Int = 4, history: Int = 2) throws -> LiveSession
    {
        let size = try #require(LiveSize(columns: columns, rows: rows))
        var session = LiveSession(size: size, historyLimit: history)
        try #require(session.start() == true)
        return session
    }

    @Test
    func movementAndReportsUseCurrentGeometry() throws {
        var shell = try child()
        _ = shell.read("\(csi)3;2H\tA\u{8}B\rC")
        #expect(shell.export() == "\n\nC       B\n\n")
        _ = shell.read("\(csi)1A\(csi)6G\(csi)2C\(csi)D")
        #expect(shell.read("\(csi)6n") == [.reply(Array("\(csi)2;7R".utf8))])
        _ = shell.read("\(csi)E\(csi)7d\(csi)1F\(csi)2a")
        #expect(shell.read("\(csi)?6n") == [.reply(Array("\(csi)?3;3R".utf8))])
        let reports = shell.read("\(csi)5n\(csi)c\(csi)18t")
        #expect(reports == ["0n", "?1;2c", "8;4;12t"].map { .reply(Array((csi + $0).utf8)) })
        #expect(shell.read("\(csi)4n\(csi)>0c\(csi)8;1;1t\(csi)?88n\(csi)9q").isEmpty)
    }

    @Test
    func editingAndInsertModeChangeTheNextPrint() throws {
        var value = try child(6, 2)
        _ = value.read("abcd\r\(csi)4hX\(csi)4l\(csi)P")
        #expect(value.export() == "Xbcd\n\n")
        _ = value.read("\(csi)@z\(csi)2X")
        #expect(value.export() == "Xz  d\n\n")
        _ = value.read("\(csi)K")
        #expect(value.export() == "Xz\n\n")
        _ = value.read("\(csi)2J\(csi)H\(csi)?7lABCDEFG")
        #expect(value.export() == "ABCDEG\n\n")
        _ = value.read("\(csi)?7h!!")
        #expect(value.export() == "ABCDE!!\n")
    }

    @Test
    func editsPreserveRowsOutsideTheScrollingRegion() throws {
        var value = try child(4, 4)
        _ = value.read("A\r\nB\r\nC\r\nD\(csi)2;2r\(csi)2;5r")
        #expect(value.cursor?.row == 3 && value.cursor?.column == 1)
        _ = value.read("\(csi)2;3r")
        #expect(value.cursor?.row == 0 && value.cursor?.column == 0)
        _ = value.read("\(csi)?6h")
        #expect(value.cursor?.row == 1 && value.cursor?.column == 0)
        #expect(value.read("\(csi)6n") == [.reply(Array("\(csi)1;1R".utf8))])
        _ = value.read("\(csi)M")
        #expect(value.export() == "A\nC\n\nD\n")
        _ = value.read("\(csi)L")
        #expect(value.export() == "A\n\nC\nD\n")
        for (move, row) in [("9B", 2), ("9B", 2), ("9A", 1), ("9A", 1)] {
            _ = value.read(csi + move)
            #expect(value.cursor?.row == row, "After \(move)")
        }
        _ = value.read("\(csi)S\(csi)T\(csi)3;1r\(csi)3;1H\(escape)D")
        #expect(value.export() == "A\nC\n\nD\n")
        _ = value.read("\(csi)H\(escape)M\(csi)?6l\(csi)r")
        #expect(value.export() == "A\n\nC\nD\n")
        #expect(value.historyCount == 0)
        _ = value.read("\(csi)3G\(escape)E*\(escape)D")
        #expect(value.export() == "A\n*\nC\nD\n")
        #expect(value.cursor?.row == 2 && value.cursor?.column == 1)
    }

    @Test
    func saveRestoreAndModesAreOrdered() throws {
        var shell = try child()
        _ = shell.read("X\(csi)31m\(escape)7\(csi)0m\(csi)4;1H\(escape)8Y")
        #expect(shell.viewport()[0][1].style.foreground == .indexed(1))
        _ = shell.read("\(csi)?1;25;2004h\(csi)?1048h\(csi)2;2H\(csi)?1048l")
        #expect(shell.applicationCursor && shell.bracketedPaste)
        _ = shell.read("\(csi)s\(csi)4;4H\(csi)uZ\(csi)?25l")
        #expect(shell.cursor == nil)
        #expect(shell.export() == "XYZ\n\n\n\n")
        _ = shell.read("\(csi)?25h\(csi)?77h\(csi)?88l")
        #expect(shell.cursor?.column == 3)
        _ = shell.read("\(csi)?1049h\(csi)32mA\(csi)?1049lB")
        #expect(shell.viewport()[0][3].style.foreground == .indexed(1))
        _ = shell.read("\(escape)c")
        #expect(!shell.applicationCursor && !shell.bracketedPaste)
        #expect(shell.cursor?.row == 0)
        #expect(shell.export() == "\n\n\n\n")
    }

    @Test
    func alternateRetainsInvisibleColumnsAndIsolatesHistory() throws {
        var left = try child(6, 2)
        _ = left.read("one\r\ntwo\r\nthree\(csi)?1049h")
        var right = left
        _ = left.read("ABCDEFG")
        _ = right.read("ABXYZZG")
        let narrow = try #require(LiveSize(columns: 2, rows: 2))
        let wide = left.size
        _ = left.resize(narrow)
        _ = right.resize(narrow)
        #expect(left.viewport() == right.viewport())
        #expect(left.export() == "ABCDEFG\n")
        #expect(right.export() == "ABXYZZG\n")
        #expect(left.alternate && left.historyCount == 0)
        _ = left.resize(wide)
        #expect(left.viewport()[0].map(\.text).joined() == "ABCDEF")
        _ = left.read("\(csi)?1049h\(csi)?1049l")
        // Seven physical rows at width two must fit two live and two retained.
        // The last column of "two" and all three rows of "three" survive.
        #expect(left.export() == "o\nthree\n")
        #expect(left.historyCount == 0)
        _ = left.read("\(csi)?47h")
        #expect(left.export() == "ABCDEFG\n")
        _ = left.read("\(csi)?1047l\(csi)?47h")
        #expect(left.export() == "\n\n")
    }

    @Test
    func hiddenPageNeedsFiveHistoryRowsToSurviveTheSameResize() throws {
        var child = try child(6, 2, history: 5)
        let wide = child.size
        let narrow = try #require(LiveSize(columns: 2, rows: 2))
        _ = child.read("one\r\ntwo\r\nthree\(csi)?1049hABXYZZG")
        _ = child.resize(narrow)
        var branch = child
        _ = branch.read("\(csi)?1049l")
        #expect(branch.historyCount == 5)
        #expect(branch.export() == "one\ntwo\nthree\n")
        _ = child.resize(wide)
        _ = child.read("\(csi)?1049l")
        #expect(child.export() == branch.export())
        #expect(child.historyCount == 1)
    }

    @Test
    func historyStaysAnchoredAndDoesNotFollowReports() throws {
        var value = try child(4, 2)
        _ = value.read("A\r\nB\r\nC")
        value.scroll(by: .max)
        let reading = value.viewport()
        #expect(value.scrolledBack == 1 && value.cursor == nil)
        _ = value.read("\r\nD\(csi)6n")
        #expect(value.viewport() == reading)
        _ = value.read("\r\nE")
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
        var shell = try child()
        let osc = escape + "]"
        let result = shell.read(
            osc + "999;c;?\u{7}" + osc + "7501;state=done\u{7}" + osc + "2;ok\u{7}")
        #expect(result == [.report(code: 7501, text: "state=done"), .title("ok")])
        #expect(shell.export() == "\n\n\n\n")
        _ = shell.read("\(csi)8msecret\(csi)0m\(escape)=\u{e}")
        #expect(shell.export() == "      \n\n\n\n")
    }

    @Test
    func clipboardReportsLeaveConsentToTheHostAndDoNotBlockTheNextQuery() throws {
        let osc = escape + "]52;"
        let stream = osc + "p;?\(escape)\\\(csi)6n" + osc + "c;dGV4dA==\u{7}"
        let bytes = Array(stream.utf8)
        for cut in 0...bytes.count {
            var shell = try child()
            let before = shell.receive(bytes[..<cut])
            let after = shell.receive(bytes[cut...])
            #expect(
                before + after == [
                    .report(code: 52, text: "p;?"), .reply(Array("\(csi)1;1R".utf8)),
                    .report(code: 52, text: "c;dGV4dA=="),
                ])
        }
        var shell = try child()
        #expect(shell.read(osc + "p;?\n\u{7}").isEmpty)
        #expect(shell.read(osc + "c;" + String(repeating: "A", count: 4092) + "\u{7}").isEmpty)
        #expect(shell.export() == "\n\n\n\n")
    }

    @Test
    func geometryAndFinalUTF8RespectTheLifecycle() throws {
        #expect(LiveSize(columns: 1, rows: 1) == nil)
        #expect(LiveSize(columns: 2, rows: 501) == nil)
        var shell = try child()
        let same = shell.size
        let next = try #require(LiveSize(columns: 6, rows: 2))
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
        var parent = try child(3, 2, history: 0)
        #expect(parent.read("abc\(csi)6n") == [.reply(Array("\(csi)1;3R".utf8))])
        var branch = parent
        let narrow = try #require(LiveSize(columns: 2, rows: 2))
        #expect(branch.resize(narrow) == true)
        #expect(branch.export() == "abc\n" && branch.historyCount == 0)
        #expect(branch.read("X\(csi)6n") == [.reply(Array("\(csi)2;2R".utf8))])
        #expect(Array(branch.export().utf8) == Array("abcX\n".utf8))
        #expect(parent.export() == "abc\n\n" && parent.historyCount == 0)
        #expect(parent.read("\(csi)6n") == [.reply(Array("\(csi)1;3R".utf8))])
    }

    @Test(arguments: [1, 2, 3, 4], [false, true])
    func savedAndCurrentColumnsStraddleTheWideGlyphCut(column: Int, hidden: Bool) throws {
        var parent = try child(4, 2)
        let positions = ["1;1R", "2;1R", "2;2R", "2;2R"]
        #expect(parent.read("a\(csi)31m界\(csi)\(column)G\(escape)7").isEmpty)
        #expect(parent.read("\(csi)\(5 - column)G").isEmpty)
        var branch = parent
        if hidden { #expect(branch.read("\(csi)?1049hALT").isEmpty) }
        let narrow = try #require(LiveSize(columns: 2, rows: 2))
        #expect(branch.resize(narrow) == true)
        if hidden { #expect(branch.read("\(csi)?1049l").isEmpty) }
        let current = Array((csi + positions[4 - column]).utf8)
        let saved = Array((csi + positions[column - 1]).utf8)
        #expect(branch.read("\(csi)6n") == [.reply(current)])
        #expect(branch.read("\(escape)8\(csi)6n") == [.reply(saved)])
        #expect(branch.export() == "a界\n")
        #expect(branch.read("X").isEmpty)
        let replacements = ["X界\n", "aX\n", "a X\n", "a界X\n"]
        #expect(branch.export() == replacements[column - 1])
        #expect(parent.read("\(escape)8\(csi)6n") == [.reply(Array("\(csi)1;\(column)R".utf8))])
        #expect(parent.export() == "a界\n\n")
    }
}
