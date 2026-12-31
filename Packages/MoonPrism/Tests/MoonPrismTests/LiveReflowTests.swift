// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveReflowTests {
    private let csi = "\u{1b}["

    @Test(arguments: [false, true])
    func wideGlyphKeepsItsStyleAndLastPrintAcrossACut(hidden: Bool) throws {
        var parent = try terminal(4, 2, history: 2, showing: "a\(csi)31m界\u{1b}7")
        var branch = parent
        if hidden { branch.expectOutput("\(csi)?1049hALT") }
        #expect(branch.resize(try liveSize(2, 2)) == true)
        if hidden { branch.expectOutput("\(csi)?1049l") }
        let view = branch.viewport()
        #expect(view.map { $0.map(\.text) } == [["a", ""], ["界", ""]])
        #expect(view.map { $0.map(\.width) } == [[1, 1], [2, 0]])
        #expect(branch.textRows().map(\.unused) == [1, 0])
        #expect(view[0][1].style == LiveStyle())
        #expect(view[1][0].style.foreground == .indexed(1))
        #expect(view[1][1].style == view[1][0].style)
        #expect(branch.viewportJoins == [false, true])
        #expect(branch.viewportClips.allSatisfy { !$0.start && !$0.end })
        checkContinuations(branch)
        #expect(branch.viewport() == view && branch.historyCount == 0)
        #expect(branch.export() == "a界\n")
        #expect(parent.export() == "a界\n\n" && parent.historyCount == 0)
        parent.expectOutput("\(csi)6n", effects: [.reply("\(csi)1;4R")])
    }

    private func checkContinuations(_ source: LiveSession) {
        var query = source
        let reply = LiveEffect.reply("\(csi)2;2R")
        query.expectOutput("\(csi)6n", effects: [reply])
        var restored = source
        restored.expectOutput("\(csi)H\u{1b}8\(csi)6n", effects: [reply])
        restored.expectOutput("X", exports: "a界X\n")
        var combined = source
        combined.expectOutput("\u{301}\(csi)6n", effects: [reply])
        #expect(Array(combined.export().utf8) == Array("a界\u{301}\n".utf8))
        var printed = source
        printed.expectOutput("X\(csi)6n", effects: [reply])
        #expect(printed.historyCount == 1 && printed.export() == "a界X\n")
        #expect(printed.viewportClips.map(\.start) == [true, false])
        printed.scroll(by: 1)
        #expect(printed.viewport() == source.viewport())
        #expect(printed.viewportClips.map(\.end) == [false, true])
    }

    @Test
    func joinedScreenRowsContinueThePartialHistoryRowBeforeEviction() throws {
        var parent = try terminal(4, 2, history: 2, showing: "abcde\(csi)31m界fg")
        #expect(parent.historyCount == 1 && parent.viewportJoins == [true, true])
        var branch = parent
        #expect(branch.resize(try liveSize(6, 2)) == true)
        #expect(branch.historyCount == 0 && branch.viewportJoins == [false, true])
        #expect(branch.visible == ["abcde", "界fg"])
        branch.expectOutput("\(csi)6n", effects: [.reply("\(csi)2;5R")])
        #expect(branch.resize(try liveSize(2, 2)) == true)
        branch.expectOutput("\(csi)6n", effects: [.reply("\(csi)2;2R")])
        #expect(branch.export() == "cde界fg\n" && branch.historyCount == 2)
        #expect(branch.viewport()[0][1].style.foreground == .indexed(1))
        branch.scroll(by: 2)
        #expect(branch.visible == ["cd", "e"])
        #expect(branch.viewportJoins == [true, true])
        #expect(branch.viewportClips.map(\.start) == [true, false])
        #expect(branch.viewportClips.map(\.end) == [false, true])
        #expect(parent.export() == "abcde界fg\n" && parent.scrolledBack == 0)
        parent.expectOutput("\(csi)6n", effects: [.reply("\(csi)2;2R")])
    }

    @Test
    func emptyAndPaddedRowsClampWithoutWrapping() throws {
        var parent = try terminal(6, 3, history: 2, showing: "A\(csi)3G\u{1b}7\r\n\(csi)5G")
        var branch = parent
        #expect(branch.resize(try liveSize(2, 3)) == true)
        branch.expectOutput("\(csi)6n", effects: [.reply("\(csi)2;2R")])
        branch.expectOutput(
            "X\u{1b}8Y\(csi)6n", effects: [.reply("\(csi)1;2R")], exports: "AY\n X\n\n")
        #expect(parent.export() == "A\n\n\n")
        parent.expectOutput("\(csi)6n", effects: [.reply("\(csi)2;5R")])
    }

    @Test
    func aThousandSlotsKeepEveryGlyphAndTheNextReply() throws {
        let ascii = String(repeating: "a", count: 1_000)
        let full = String(repeating: "a", count: 37)
        try checkLongRow(ascii, rows: Array(repeating: full, count: 27) + ["a"], reply: "28;2R")
        let unit = "a界e\u{301}"
        let first = String(repeating: unit, count: 9) + "a"
        let middle = String(repeating: "界e\u{301}a", count: 9)
        let last = String(repeating: "界e\u{301}a", count: 6) + "界e\u{301}"
        let rows = [first] + Array(repeating: middle, count: 26) + [last]
        try checkLongRow(String(repeating: unit, count: 250), rows: rows, reply: "28;28R")
    }

    private func checkLongRow(_ text: String, rows: [String], reply: String) throws {
        var parent = try terminal(1_000, 32, history: 2, showing: text)
        var branch = parent
        #expect(branch.resize(try liveSize(37, 32)) == true)
        branch.expectOutput("\(csi)6n", effects: [.reply(csi + reply)])
        let expected = rows + ["", "", "", ""]
        let visible = branch.visible
        #expect(visible == expected)
        #expect(branch.historyCount == 0)
        #expect(Array(branch.export().utf8) == Array((text + "\n\n\n\n\n").utf8))
        parent.expectOutput("\(csi)6n", effects: [.reply("\(csi)1;1000R")])
        let source = parent.viewport()[0]
        #expect(Array(source.map(\.text).joined().utf8) == Array(text.utf8))
        checkReflowPass(source, against: branch.viewport())
    }
}
