// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LiveSessionTests {
    @Test(arguments: [false, true])
    func removingAPredecessorNeverInventsALineBeginning(hardBreak: Bool) throws {
        let text = "https://example.org" + (hardBreak ? "\r\n" : "") + "/guide.txt"
        for edit in ["\u{1b}[H\u{1b}[M", "\r\nnext\r\nlast\u{1b}[3J"] {
            var session = try live(19, 3)
            for byte in (text + edit).utf8 { _ = session.receive([byte]) }
            for width in [19, 20, 15] {
                _ = session.resize(try #require(LiveSize(columns: width, rows: 3)))
                #expect(session.textRows().first?.text == "/guide.txt")
                #expect(session.viewportJoins.first == false)
                #expect(session.viewportClips.map(\.start) == [!hardBreak, false, false])
            }
            _ = session.read("\u{1b}[H/")
            #expect(session.viewportClips.first?.start == !hardBreak)
            _ = session.read("\r\u{1b}[2K/guide.txt")
            #expect(session.viewportClips.first?.start == false)
        }
    }

    @Test
    func partialDeletionDoesNotJoinUnrelatedRows() throws {
        var session = try live(19, 4)
        _ = session.read("before\r\nhttps://example.org/guide.txt\u{1b}[2;1H\u{1b}[M")
        #expect(session.export() == "before\n/guide.txt\n\n\n")
        #expect(session.viewportClips.map(\.start) == [false, true, false, false])
        _ = session.read("\u{1b}[2K/guide.txt")
        #expect(session.viewportClips.map(\.start) == [false, false, false, false])
    }

    @Test(arguments: ["\u{1b}[2K", "\r\n"])
    func severingAWrapKeepsTheSurvivingSuffixClipped(edit: String) throws {
        var session = try live(19, 3)
        _ = session.read("https://example.org/guide.txt\u{1b}[H" + edit)
        #expect(session.viewportJoins == [false, false, false])
        #expect(session.viewportClips.map(\.start) == [false, true, false])
        #expect(session.textRows()[1].text == "/guide.txt")
        _ = session.read("\u{1b}[2;1H\u{1b}[2K/guide.txt")
        #expect(session.viewportClips.map(\.start) == [false, false, false])
    }

    @Test(arguments: [false, true])
    func scrolledViewportIdentifiesBothEdgesOfAWrap(hardBreak: Bool) throws {
        var session = try live(10, 2)
        _ = session.read("line\r\n/guide.txt" + (hardBreak ? "\r\n" : "") + "XYZ\r\nnew")
        #expect(session.viewportClips.first?.start == !hardBreak)
        session.scroll(by: 2)
        #expect(session.viewportClips.map(\.end) == [false, !hardBreak])
        session.scroll(by: -1)
        #expect(session.viewportClips.map(\.end) == [false, false])
        #expect(session.viewportClips.map(\.start) == [false, false])
    }

    @Test
    func alternateHiddenSuffixSeparatesBothVisibleFragments() throws {
        var session = try live(14, 2)
        _ = session.read("\u{1b}[?1049h./guide.txtXYZ/more")
        _ = session.resize(try #require(LiveSize(columns: 11, rows: 2)))
        #expect(session.textRows().map(\.text) == ["./guide.txt", "/more"])
        #expect(session.viewportClips.map(\.end) == [true, false])
        #expect(session.viewportClips.map(\.start) == [false, true])
        _ = session.resize(try #require(LiveSize(columns: 14, rows: 2)))
        #expect(session.viewportClips.map(\.end) == [false, false])
        #expect(session.viewportClips.map(\.start) == [false, false])
    }

    @Test(arguments: [false, true])
    func reflowRetainsTheMissingBeginningOfAVisibleRow(hardBreak: Bool) throws {
        let size = try #require(LiveSize(columns: 19, rows: 3))
        var session = LiveSession(size: size, historyLimit: 0)
        try #require(session.start() == true)
        let separator = hardBreak ? "\r\n" : ""
        _ = session.read("https://example.org" + separator + "/guide.txt\r\nnext\r\nlast")
        for width in [19, 20, 15] {
            let next = try #require(LiveSize(columns: width, rows: 3))
            _ = session.resize(next)
            #expect(session.textRows().map(\.text) == ["/guide.txt", "next", "last"])
            #expect(session.viewportJoins == [!hardBreak, false, false])
        }
    }

    @Test
    func sameScreenDifferentFuture() throws {
        var parent = try live(6, 2)
        let hidden = "\u{1b}[?1049hstatus"
        var sibling = parent
        #expect(parent.read("secret" + hidden).isEmpty)
        #expect(sibling.read("second" + hidden).isEmpty)
        #expect(parent.viewport() == sibling.viewport())
        #expect(parent.export() == "status\n\n")
        let next = try #require(LiveSize(columns: 3, rows: 2))
        #expect(parent.resize(next) == true)
        _ = parent.read("\u{1b}[?1049l")
        _ = sibling.read("\u{1b}[?1049l")
        #expect(parent.export().contains("secret\n"))
        #expect(sibling.export() == "second\n\n")
        #expect(parent.columns == 3 && parent.rows == 2)
    }

    @Test
    func activeRowsDistinguishMarginGapsFromTypedSpacesAndHideInactiveContent() throws {
        var session = try live(4, 2)
        _ = session.read("123界\rA\r\n123 A")
        let rows = session.textRows()
        #expect(rows.map(\.text) == ["123", "A", "123 ", "A"])
        #expect(rows.map(\.unused) == [1, 3, 0, 3])
        #expect(rows.map(\.joined) == [false, true, false, true])
        session.scroll(by: 1)
        #expect(session.viewportJoins == [true, false])
        _ = session.read("\u{1b}[?1049h\u{1b}[8mX\u{1b}[0mZ界")
        #expect(session.resize(try #require(LiveSize(columns: 3, rows: 2))))
        #expect(session.textRows().map(\.text) == [" Z", ""])
        #expect(session.textRows().map(\.unused) == [1, 3])
        #expect(session.export() == " Z界\n\n")
    }

    @Test
    func childCanAskTwiceAcrossAnySplit() throws {
        let data = Array("a好\u{1b}[6n\u{1b}[6n\u{1b}]0;demo\u{7}\u{7}".utf8)
        let reply = LiveEffect.reply(Array("\u{1b}[1;4R".utf8))
        for boundary in 0...data.count {
            var value = try live(12, 3)
            let before = value.receive(data[..<boundary])
            let after = value.receive(data[boundary...])
            #expect(before + after == [reply, reply, .title("demo"), .bell])
            #expect(value.export() == "a好\n\n\n")
        }
    }

    @Test
    func aSessionLaunchesAndTerminatesOnce() throws {
        let size = try #require(LiveSize(columns: 6, rows: 2))
        var value = LiveSession(size: size)
        #expect(value.receive([65]).isEmpty)
        #expect(value.input([65]) == nil)
        #expect(value.start() == true)
        #expect(value.start() == false)
        #expect(value.input([65]) == .input([65]))
        #expect(value.input([65]) == .input([65]))
        _ = value.read("ready")
        #expect(value.end(.exited(0)) == true)
        #expect(value.end(.launchFailed) == false)
        #expect(value.input([13]) == nil)
        #expect(value.read("\u{7}late").isEmpty)
        #expect(value.export() == "ready\n\n")
        #expect(value.close() == true)
        #expect(value.close() == false)
        #expect(value.start() == false)
    }

    private func live(_ width: Int, _ height: Int) throws -> LiveSession {
        var value = LiveSession(size: try #require(LiveSize(columns: width, rows: height)))
        #expect(value.start() == true)
        return value
    }
}

extension LiveSession {
    mutating func read(_ text: String) -> [LiveEffect] {
        receive(Array(text.utf8)[...])
    }
}
