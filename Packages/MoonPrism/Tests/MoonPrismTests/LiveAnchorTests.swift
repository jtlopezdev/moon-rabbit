// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LiveAnchorTests {
    private func reading(_ text: String, back: Int, limit: Int = 20) throws -> LiveSession {
        let size = try #require(LiveSize(columns: 4, rows: 2))
        var page = LiveSession(size: size, historyLimit: limit)
        try #require(page.start() == true)
        #expect(page.read(text).isEmpty)
        page.scroll(by: back)
        return page
    }

    private func visible(_ page: LiveSession) -> [String] {
        page.viewport().map { $0.map(\.text).joined() }
    }

    @Test
    func resizingKeepsTheFirstVisibleTextAndReportsTheLiveCursor() throws {
        let old = try reading("ABCD\r\nEFGH\r\nIJKL\r\nMNOP", back: 2)
        let narrow = try #require(LiveSize(columns: 2, rows: 3))
        let query = Array("\u{1b}[6n".utf8)
        let answer = LiveEffect.reply(Array("\u{1b}[3;2R".utf8))
        for cut in 0...query.count {
            let first = LiveObservation.output(Array(query.prefix(cut)))
            let last = LiveObservation.output(Array(query.dropFirst(cut)))
            let run = old.replay([.resize(narrow), first, last, .output(query)])
            let groups: [[LiveEffect]] = cut == query.count ? [[answer], []] : [[], [answer]]
            #expect(run.effects == [[]] + groups + [[answer]])
            #expect(run.state.scrolledBack == 5 && run.state.cursor == nil)
            #expect(visible(run.state) == ["AB", "CD", "EF"])
            #expect(run.state.viewportJoins == [false, true, false])
            #expect(run.state.viewportClips.map(\.end) == [false, false, true])
            #expect(run.state.export() == old.export())
        }
        #expect(visible(old) == ["ABCD", "EFGH"])
    }

    @Test
    func heightMovesRowsBetweenTheScreenAndHistoryUnderTheReader() throws {
        let old = try reading("one\r\ntwo\r\ntri\r\nfour\r\nfive", back: 2)
        let short = try #require(LiveSize(columns: 4, rows: 1))
        let tall = try #require(LiveSize(columns: 4, rows: 3))
        let full = try #require(LiveSize(columns: 4, rows: 5))
        let less = old.replay([.resize(short)]).state
        #expect(visible(less) == ["two"] && less.scrolledBack == 3)
        let more = less.replay([.resize(tall)]).state
        #expect(visible(more) == ["two", "tri", "four"] && more.scrolledBack == 1)
        let live = more.replay([.resize(full)]).state
        #expect(live.scrolledBack == 0 && live.cursor != nil)
        #expect(visible(live.replay([.resize(short)]).state) == ["five"])
    }

    @Test
    func scrollLimitsFollowTheRetainedRowsAfterAPartialReturn() throws {
        let size = try #require(LiveSize(columns: 2, rows: 2))
        var page = LiveSession(size: size, historyLimit: 3)
        try #require(page.start() == true)
        _ = page.read("AABBCCDDEEFFGG")
        page.scroll(by: .max)
        #expect(visible(page) == ["CC", "DD"])
        page.scroll(by: -2)
        #expect(visible(page) == ["EE", "FF"])
        let tall = try #require(LiveSize(columns: 2, rows: 3))
        let live = page.replay([.resize(tall)]).state
        #expect(live.scrolledBack == 0 && visible(live) == ["EE", "FF", "GG"])
        let older = live.replay([.scroll(by: 1)]).state
        #expect(visible(older) == ["DD", "EE", "FF"])
        #expect(visible(older.replay([.scroll(by: .min)]).state) == visible(live))
    }

    @Test
    func joinedAnchorSurvivesWideningNewOutputAndNarrowing() throws {
        let old = try reading("abcd界XY\r\nEND\r\nmore", back: 1)
        #expect(visible(old) == ["界XY", "END"])
        let wide = try #require(LiveSize(columns: 8, rows: 2))
        let middle = old.replay([.resize(wide), .output([13, 10, 90])]).state
        #expect(visible(middle) == ["abcd界XY", "END"])
        let restored = middle.replay([.resize(old.size)]).state
        #expect(visible(restored) == ["界XY", "END"])
        #expect(restored.viewportClips[0].start)
        let moved = middle.replay([.scroll(by: -1), .resize(old.size)]).state
        #expect(visible(moved) == ["END", "more"])
        #expect(visible(old) == ["界XY", "END"])
    }

    @Test
    func anEvictedAnchorStopsAtTheOldestSurvivingFragment() throws {
        let old = try reading("ABCD\r\nEFGH\r\nIJKL\r\nMNOP", back: 2, limit: 3)
        let narrow = try #require(LiveSize(columns: 2, rows: 2))
        let next = old.replay([.resize(narrow)]).state
        #expect(next.scrolledBack == 3 && next.historyCount == 3)
        #expect(visible(next) == ["GH", "IJ"])
        #expect(next.viewportClips[0].start)
        #expect(next.export() == "GH\nIJKL\nMNOP\n")
    }

    @Test
    func clearHistoryThenScrollIsIndependentOfReadBoundaries() throws {
        let size = try #require(LiveSize(columns: 4, rows: 2))
        var parent = LiveSession(size: size)
        _ = parent.start()
        _ = parent.read("A\r\nB\r\nC")
        parent.scroll(by: 1)
        let data = Array("\u{1b}[3J\r\nD".utf8)
        for index in 0...data.count {
            var branch = parent
            _ = branch.receive(data[..<index])
            _ = branch.receive(data[index...])
            #expect(branch.scrolledBack == 0)
            #expect(branch.viewport()[0][0].text == "C")
            #expect(branch.viewport()[1][0].text == "D")
        }
    }

    @Test
    func finishingATruncatedScalarAlsoKeepsTheReaderInPlace() throws {
        var session = LiveSession(size: try #require(LiveSize(columns: 2, rows: 2)))
        _ = session.start()
        _ = session.read("ABCDEF")
        session.scroll(by: 1)
        let reading = session.viewport()
        _ = session.receive([0xe2])
        _ = session.end(.exited(0))
        #expect(session.export() == "ABCDEF�\n")
        #expect(session.scrolledBack == 2)
        #expect(session.viewport() == reading)
    }
}

extension LiveAnchorTests {
    @Test
    func losingEarlierRowsDuringReflowAndOutputKeepsTheSameText() throws {
        let old = try reading("ABCD\r\nEFGH\r\nIJKL\r\nMNOP", back: 1, limit: 5)
        let narrow = try #require(LiveSize(columns: 2, rows: 2))
        let resized = old.replay([.resize(narrow)]).state
        #expect(resized.export() == "CD\nEFGH\nIJKL\nMNOP\n")
        #expect(visible(resized) == ["EF", "GH"] && resized.scrolledBack == 4)
        let oldest = resized.replay([.output(Array("\r\nQR".utf8))]).state
        #expect(visible(oldest) == ["EF", "GH"] && oldest.scrolledBack == 5)
        #expect(oldest.sharesViewportRows(0..<2, with: resized))
        let clipped = oldest.replay([.output(Array("\r\nST".utf8))]).state
        #expect(visible(clipped) == ["GH", "IJ"] && clipped.viewportClips[0].start)
        #expect(visible(resized) == ["EF", "GH"] && resized.scrolledBack == 4)
    }

    @Test
    func evictingAJoinedAnchorStartsTheNextRowAtItsFirstColumn() throws {
        let old = try reading("abcd界XY\r\n12345678\r\nmore", back: 2, limit: 3)
        #expect(visible(old) == ["界XY", "1234"])
        let wide = try #require(LiveSize(columns: 8, rows: 2))
        let joined = old.replay([.resize(wide)]).state
        #expect(visible(joined) == ["abcd界XY", "12345678"])
        let evicted = joined.replay([.output(Array("\r\nEND\r\nFIVE\r\nlast".utf8))]).state
        #expect(visible(evicted) == ["12345678", "more"])
        let narrow = try #require(LiveSize(columns: 4, rows: 3))
        let next = evicted.replay([.resize(narrow)]).state
        #expect(visible(next) == ["1234", "5678", "more"])
        #expect(next.scrolledBack == 3 && !next.viewportClips[0].start)
    }

    @Test(arguments: [47, 1047, 1049])
    func onlyAnActualPageSwitchEndsReadingHistory(mode: Int) throws {
        let old = try reading("ABCD\r\nEFGH\r\nIJKL\r\nMNOP", back: 2)
        let leave = "\u{1b}[?\(mode)l"
        let unchanged = old.replay([.output(Array(leave.utf8))]).state
        #expect(unchanged.scrolledBack == 2 && visible(unchanged) == ["ABCD", "EFGH"])
        let bytes = Array("\u{1b}[?\(mode)hALT\(leave)\r\nQRST".utf8)
        for cut in 0...bytes.count {
            var next = old
            #expect(next.receive(bytes[..<cut]).isEmpty)
            #expect(next.receive(bytes[cut...]).isEmpty)
            #expect(next.scrolledBack == 0 && next.historyCount == 3)
            #expect(visible(next) == ["MNOP", "QRST"] && next.cursor != nil)
        }
    }
}
