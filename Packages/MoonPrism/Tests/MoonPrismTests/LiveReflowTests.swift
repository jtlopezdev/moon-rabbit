// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LiveReflowTests {
    private let csi = "\u{1b}["

    private func session(columns: Int = 4, rows: Int = 2) throws -> LiveSession {
        let size = try #require(LiveSize(columns: columns, rows: rows))
        var session = LiveSession(size: size, historyLimit: 2)
        try #require(session.start() == true)
        return session
    }

    @Test(arguments: [false, true])
    func wideGlyphKeepsItsStyleAndLastPrintAcrossACut(hidden: Bool) throws {
        var parent = try session()
        #expect(parent.read("a\(csi)31m界\u{1b}7").isEmpty)
        var branch = parent
        if hidden { #expect(branch.read("\(csi)?1049hALT").isEmpty) }
        let narrow = try #require(LiveSize(columns: 2, rows: 2))
        #expect(branch.resize(narrow) == true)
        if hidden { #expect(branch.read("\(csi)?1049l").isEmpty) }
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
        #expect(parent.read("\(csi)6n") == [.reply(Array("\(csi)1;4R".utf8))])
    }

    private func checkContinuations(_ source: LiveSession) {
        var query = source
        let reply = LiveEffect.reply(Array("\(csi)2;2R".utf8))
        #expect(query.read("\(csi)6n") == [reply])
        var restored = source
        #expect(restored.read("\(csi)H\u{1b}8\(csi)6n") == [reply])
        #expect(restored.read("X").isEmpty)
        #expect(restored.export() == "a界X\n")
        var combined = source
        #expect(combined.read("\u{301}\(csi)6n") == [reply])
        #expect(Array(combined.export().utf8) == Array("a界\u{301}\n".utf8))
        var printed = source
        #expect(printed.read("X\(csi)6n") == [reply])
        #expect(printed.historyCount == 1 && printed.export() == "a界X\n")
        #expect(printed.viewportClips.map(\.start) == [true, false])
        printed.scroll(by: 1)
        #expect(printed.viewport() == source.viewport())
        #expect(printed.viewportClips.map(\.end) == [false, true])
    }

    @Test
    func joinedScreenRowsContinueThePartialHistoryRowBeforeEviction() throws {
        var parent = try session()
        #expect(parent.read("abcde\(csi)31m界fg").isEmpty)
        #expect(parent.historyCount == 1 && parent.viewportJoins == [true, true])
        var branch = parent
        let wide = try #require(LiveSize(columns: 6, rows: 2))
        #expect(branch.resize(wide) == true)
        #expect(branch.historyCount == 0 && branch.viewportJoins == [false, true])
        #expect(branch.viewport().map { $0.map(\.text).joined() } == ["abcde", "界fg"])
        #expect(branch.read("\(csi)6n") == [.reply(Array("\(csi)2;5R".utf8))])
        let narrow = try #require(LiveSize(columns: 2, rows: 2))
        #expect(branch.resize(narrow) == true)
        #expect(branch.read("\(csi)6n") == [.reply(Array("\(csi)2;2R".utf8))])
        #expect(branch.export() == "cde界fg\n" && branch.historyCount == 2)
        #expect(branch.viewport()[0][1].style.foreground == .indexed(1))
        branch.scroll(by: 2)
        #expect(branch.viewport().map { $0.map(\.text).joined() } == ["cd", "e"])
        #expect(branch.viewportJoins == [true, true])
        #expect(branch.viewportClips.map(\.start) == [true, false])
        #expect(branch.viewportClips.map(\.end) == [false, true])
        #expect(parent.export() == "abcde界fg\n" && parent.scrolledBack == 0)
        #expect(parent.read("\(csi)6n") == [.reply(Array("\(csi)2;2R".utf8))])
    }

    @Test
    func emptyAndPaddedRowsClampWithoutWrapping() throws {
        var parent = try session(columns: 6, rows: 3)
        #expect(parent.read("A\(csi)3G\u{1b}7\r\n\(csi)5G").isEmpty)
        var branch = parent
        let narrow = try #require(LiveSize(columns: 2, rows: 3))
        #expect(branch.resize(narrow) == true)
        #expect(branch.read("\(csi)6n") == [.reply(Array("\(csi)2;2R".utf8))])
        #expect(branch.read("X\u{1b}8Y\(csi)6n") == [.reply(Array("\(csi)1;2R".utf8))])
        #expect(branch.export() == "AY\n X\n\n")
        #expect(parent.export() == "A\n\n\n")
        #expect(parent.read("\(csi)6n") == [.reply(Array("\(csi)2;5R".utf8))])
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
        var parent = try session(columns: 1_000, rows: 32)
        #expect(parent.read(text).isEmpty)
        var branch = parent
        let narrow = try #require(LiveSize(columns: 37, rows: 32))
        #expect(branch.resize(narrow) == true)
        #expect(branch.read("\(csi)6n") == [.reply(Array((csi + reply).utf8))])
        let expected = rows + ["", "", "", ""]
        let visible = branch.viewport().map { $0.map(\.text).joined() }
        #expect(visible == expected)
        #expect(branch.historyCount == 0)
        #expect(Array(branch.export().utf8) == Array((text + "\n\n\n\n\n").utf8))
        #expect(parent.read("\(csi)6n") == [.reply(Array("\(csi)1;1000R".utf8))])
        let source = parent.viewport()[0]
        #expect(Array(source.map(\.text).joined().utf8) == Array(text.utf8))
        checkReflowPass(source, against: branch.viewport())
    }
}
