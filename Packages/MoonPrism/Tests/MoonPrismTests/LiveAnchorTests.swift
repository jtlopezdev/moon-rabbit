// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveAnchorTests {
    private func reading(_ text: String, back: Int, limit: Int = 20) throws -> LiveSession {
        var page = try terminal(4, 2, history: limit, showing: text)
        page.scroll(by: back)
        return page
    }

    @Test
    func resizingKeepsTheFirstVisibleTextAndReportsTheLiveCursor() throws {
        let old = try reading("ABCD\r\nEFGH\r\nIJKL\r\nMNOP", back: 2)
        let narrow = try liveSize(2, 3)
        let query = Array("\u{1b}[6n".utf8)
        let answer = LiveEffect.reply("\u{1b}[3;2R")
        for cut in 0...query.count {
            let first = LiveObservation.output(Array(query.prefix(cut)))
            let last = LiveObservation.output(Array(query.dropFirst(cut)))
            let run = old.replay([.resize(narrow), first, last, .output(query)])
            let groups: [[LiveEffect]] = cut == query.count ? [[answer], []] : [[], [answer]]
            #expect(run.effects == [[]] + groups + [[answer]])
            #expect(run.state.scrolledBack == 5 && run.state.cursor == nil)
            #expect(run.state.visible == ["AB", "CD", "EF"])
            #expect(run.state.viewportJoins == [false, true, false])
            #expect(run.state.viewportClips.map(\.end) == [false, false, true])
            #expect(run.state.export() == old.export())
        }
        #expect(old.visible == ["ABCD", "EFGH"])
    }

    @Test
    func heightMovesRowsBetweenTheScreenAndHistoryUnderTheReader() throws {
        let old = try reading("one\r\ntwo\r\ntri\r\nfour\r\nfive", back: 2)
        let short = try liveSize(4, 1)
        let tall = try liveSize(4, 3)
        let full = try liveSize(4, 5)
        let less = old.replay([.resize(short)]).state
        #expect(less.visible == ["two"] && less.scrolledBack == 3)
        let more = less.replay([.resize(tall)]).state
        #expect(more.visible == ["two", "tri", "four"] && more.scrolledBack == 1)
        let live = more.replay([.resize(full)]).state
        #expect(live.scrolledBack == 0 && live.cursor != nil)
        #expect(live.replay([.resize(short)]).state.visible == ["five"])
    }

    @Test
    func scrollLimitsFollowTheRetainedRowsAfterAPartialReturn() throws {
        var page = try terminal(2, 2, history: 3, showing: "AABBCCDDEEFFGG")
        page.scroll(by: .max)
        #expect(page.visible == ["CC", "DD"])
        page.scroll(by: -2)
        #expect(page.visible == ["EE", "FF"])
        let live = page.replay([.resize(try liveSize(2, 3))]).state
        #expect(live.scrolledBack == 0 && live.visible == ["EE", "FF", "GG"])
        let older = live.replay([.scroll(by: 1)]).state
        #expect(older.visible == ["DD", "EE", "FF"])
        #expect(older.replay([.scroll(by: .min)]).state.visible == live.visible)
    }

    @Test
    func joinedAnchorSurvivesWideningNewOutputAndNarrowing() throws {
        let old = try reading("abcd界XY\r\nEND\r\nmore", back: 1)
        #expect(old.visible == ["界XY", "END"])
        let middle = old.replay([.resize(try liveSize(8, 2)), .output([13, 10, 90])]).state
        #expect(middle.visible == ["abcd界XY", "END"])
        let restored = middle.replay([.resize(old.size)]).state
        #expect(restored.visible == ["界XY", "END"])
        #expect(restored.viewportClips[0].start)
        let moved = middle.replay([.scroll(by: -1), .resize(old.size)]).state
        #expect(moved.visible == ["END", "more"])
        #expect(old.visible == ["界XY", "END"])
    }

    @Test
    func anEvictedAnchorStopsAtTheOldestSurvivingFragment() throws {
        let old = try reading("ABCD\r\nEFGH\r\nIJKL\r\nMNOP", back: 2, limit: 3)
        let next = old.replay([.resize(try liveSize(2, 2))]).state
        #expect(next.scrolledBack == 3 && next.historyCount == 3)
        #expect(next.visible == ["GH", "IJ"])
        #expect(next.viewportClips[0].start)
        #expect(next.export() == "GH\nIJKL\nMNOP\n")
    }

    @Test
    func clearHistoryThenScrollIsIndependentOfReadBoundaries() throws {
        var parent = try terminal(4, 2, showing: "A\r\nB\r\nC")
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
        var session = try terminal(2, 2, showing: "ABCDEF")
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
        let resized = old.replay([.resize(try liveSize(2, 2))]).state
        #expect(resized.export() == "CD\nEFGH\nIJKL\nMNOP\n")
        #expect(resized.visible == ["EF", "GH"] && resized.scrolledBack == 4)
        let oldest = resized.replay([.output("\r\nQR")]).state
        #expect(oldest.visible == ["EF", "GH"] && oldest.scrolledBack == 5)
        #expect(oldest.sharesViewportRows(0..<2, with: resized))
        let clipped = oldest.replay([.output("\r\nST")]).state
        #expect(clipped.visible == ["GH", "IJ"] && clipped.viewportClips[0].start)
        #expect(resized.visible == ["EF", "GH"] && resized.scrolledBack == 4)
    }

    @Test
    func evictingAJoinedAnchorStartsTheNextRowAtItsFirstColumn() throws {
        let old = try reading("abcd界XY\r\n12345678\r\nmore", back: 2, limit: 3)
        #expect(old.visible == ["界XY", "1234"])
        let joined = old.replay([.resize(try liveSize(8, 2))]).state
        #expect(joined.visible == ["abcd界XY", "12345678"])
        let evicted = joined.replay([.output("\r\nEND\r\nFIVE\r\nlast")]).state
        #expect(evicted.visible == ["12345678", "more"])
        let next = evicted.replay([.resize(try liveSize(4, 3))]).state
        #expect(next.visible == ["1234", "5678", "more"])
        #expect(next.scrolledBack == 3 && !next.viewportClips[0].start)
    }

    @Test(arguments: [47, 1047, 1049])
    func onlyAnActualPageSwitchEndsReadingHistory(mode: Int) throws {
        let old = try reading("ABCD\r\nEFGH\r\nIJKL\r\nMNOP", back: 2)
        let leave = "\u{1b}[?\(mode)l"
        let unchanged = old.replay([.output(leave)]).state
        #expect(unchanged.scrolledBack == 2 && unchanged.visible == ["ABCD", "EFGH"])
        let bytes = Array("\u{1b}[?\(mode)hALT\(leave)\r\nQRST".utf8)
        for cut in 0...bytes.count {
            var next = old
            #expect(next.receive(bytes[..<cut]).isEmpty)
            #expect(next.receive(bytes[cut...]).isEmpty)
            #expect(next.scrolledBack == 0 && next.historyCount == 3)
            #expect(next.visible == ["MNOP", "QRST"] && next.cursor != nil)
        }
    }
}
