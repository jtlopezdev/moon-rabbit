// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveSessionTests {
    @Test(arguments: [false, true])
    func removingAPredecessorNeverInventsALineBeginning(hardBreak: Bool) throws {
        let text = "https://example.org" + (hardBreak ? "\r\n" : "") + "/guide.txt"
        for edit in ["\u{1b}[H\u{1b}[M", "\r\nnext\r\nlast\u{1b}[3J"] {
            var session = try terminal(19, 3)
            for byte in (text + edit).utf8 { _ = session.receive([byte]) }
            for width in [19, 20, 15] {
                _ = session.resize(try liveSize(width, 3))
                #expect(session.textRows().first?.text == "/guide.txt")
                #expect(session.viewportJoins.first == false)
                #expect(session.viewportClips.map(\.start) == [!hardBreak, false, false])
            }
            session.read("\u{1b}[H/")
            #expect(session.viewportClips.first?.start == !hardBreak)
            session.read("\r\u{1b}[2K/guide.txt")
            #expect(session.viewportClips.first?.start == false)
        }
    }

    @Test
    func insertingOrDeletingARowDetachesTheSurvivingSuffix() throws {
        var session = try terminal(
            19, 4, showing: "before\r\nhttps://example.org/guide.txt\u{1b}[2;1H")
        var inserted = session
        inserted.expectOutput(
            "\u{1b}[3;1H\u{1b}[L", exports: "before\nhttps://example.org\n\n/guide.txt\n")
        #expect(inserted.viewportClips.map(\.start) == [false, false, false, true])
        session.expectOutput("\u{1b}[M", exports: "before\n/guide.txt\n\n\n")
        #expect(session.viewportClips.map(\.start) == [false, true, false, false])
        session.read("\u{1b}[2K/guide.txt")
        #expect(session.viewportClips.map(\.start) == [false, false, false, false])
    }

    @Test(arguments: ["\u{1b}[2K", "\r\n", "\u{1b}[19X"])
    func severingAWrapKeepsTheSurvivingSuffixClipped(edit: String) throws {
        var session = try terminal(19, 3, showing: "https://example.org/guide.txt\u{1b}[H" + edit)
        #expect(session.viewportJoins == [false, false, false])
        #expect(session.viewportClips.map(\.start) == [false, true, false])
        #expect(session.textRows()[1].text == "/guide.txt")
        session.read("\u{1b}[2;1H\u{1b}[2K/guide.txt")
        #expect(session.viewportClips.map(\.start) == [false, false, false])
    }

    @Test(arguments: [false, true])
    func scrolledViewportIdentifiesBothEdgesOfAWrap(hardBreak: Bool) throws {
        var session = try terminal(
            10, 2, showing: "line\r\n/guide.txt" + (hardBreak ? "\r\n" : "") + "XYZ\r\nnew")
        #expect(session.viewportClips.first?.start == !hardBreak)
        session.scroll(by: 2)
        #expect(session.viewportClips.map(\.end) == [false, !hardBreak])
        session.scroll(by: -1)
        #expect(session.viewportClips.map(\.end) == [false, false])
        #expect(session.viewportClips.map(\.start) == [false, false])
    }

    @Test
    func alternateHiddenSuffixSeparatesBothVisibleFragments() throws {
        var session = try terminal(14, 2, showing: "\u{1b}[?1049h./guide.txtXYZ/more")
        _ = session.resize(try liveSize(11, 2))
        #expect(session.textRows().map(\.text) == ["./guide.txt", "/more"])
        #expect(session.viewportClips.map(\.end) == [true, false])
        #expect(session.viewportClips.map(\.start) == [false, true])
        _ = session.resize(try liveSize(14, 2))
        #expect(session.viewportClips.map(\.end) == [false, false])
        #expect(session.viewportClips.map(\.start) == [false, false])
    }

    @Test(arguments: [false, true])
    func reflowRetainsTheMissingBeginningOfAVisibleRow(hardBreak: Bool) throws {
        var session = try terminal(19, 3, history: 0)
        let separator = hardBreak ? "\r\n" : ""
        session.read("https://example.org" + separator + "/guide.txt\r\nnext\r\nlast")
        for width in [19, 20, 15] {
            let next = try liveSize(width, 3)
            _ = session.resize(next)
            #expect(session.textRows().map(\.text) == ["/guide.txt", "next", "last"])
            #expect(session.viewportJoins == [!hardBreak, false, false])
        }
    }

    @Test
    func sameScreenDifferentFuture() throws {
        var parent = try terminal(6, 2)
        let hidden = "\u{1b}[?1049hstatus"
        var sibling = parent
        parent.expectOutput("secret" + hidden)
        sibling.expectOutput("second" + hidden)
        #expect(parent.viewport() == sibling.viewport())
        #expect(parent.export() == "status\n\n")
        #expect(parent.resize(try liveSize(3, 2)) == true)
        parent.read("\u{1b}[?1049l")
        sibling.read("\u{1b}[?1049l")
        #expect(parent.export().contains("secret\n"))
        #expect(sibling.export() == "second\n\n")
        #expect(parent.columns == 3 && parent.rows == 2)
    }

    @Test
    func activeRowsDistinguishMarginGapsFromTypedSpacesAndHideInactiveContent() throws {
        var session = try terminal(4, 2, showing: "123界\rA\r\n123 A")
        let rows = session.textRows()
        #expect(rows.map(\.text) == ["123", "A", "123 ", "A"])
        #expect(rows.map(\.unused) == [1, 3, 0, 3])
        #expect(rows.map(\.joined) == [false, true, false, true])
        session.scroll(by: 1)
        #expect(session.viewportJoins == [true, false])
        session.read("\u{1b}[?1049h\u{1b}[8mX\u{1b}[0mZ界")
        #expect(session.resize(try liveSize(3, 2)))
        #expect(session.textRows().map(\.text) == [" Z", ""])
        #expect(session.textRows().map(\.unused) == [1, 3])
        #expect(session.export() == " Z界\n\n")
    }

    @Test
    func aSessionLaunchesAndTerminatesOnce() throws {
        let size = try liveSize(6, 2)
        var value = LiveSession(size: size)
        #expect(value.receive([65]).isEmpty)
        #expect(value.input([65]) == nil)
        #expect(value.start() == true)
        #expect(value.start() == false)
        #expect(value.input([65]) == .input([65]))
        #expect(value.input([65]) == .input([65]))
        value.read("ready")
        #expect(value.end(.exited(0)) == true)
        #expect(value.end(.launchFailed) == false)
        #expect(value.input([13]) == nil)
        value.expectOutput("\u{7}late", exports: "ready\n\n")
        #expect(value.close() == true)
        #expect(value.close() == false)
        #expect(value.start() == false)
    }
}
