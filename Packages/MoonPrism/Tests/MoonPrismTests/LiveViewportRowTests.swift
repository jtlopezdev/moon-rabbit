// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LiveViewportRowTests {
    private func screen() throws -> LiveSession {
        let size = try #require(LiveSize(columns: 16, rows: 3))
        var session = LiveSession(size: size)
        try #require(session.start() == true)
        _ = session.receive(Array("ready\r\nMR12345678:2\r\nTimer 1".utf8)[...])
        return session
    }

    @Test
    func unrelatedUpdatesKeepTheSelectedRowsAtEveryReadBoundary() throws {
        let old = try screen()
        let update = Array("\rTimer 2\u{1b}[5n".utf8)
        for cut in 0...update.count {
            var next = old
            let replies = next.receive(update[..<cut]) + next.receive(update[cut...])
            #expect(replies == [.reply(Array("\u{1b}[0n".utf8))])
            #expect(next.sharesViewportRows(0..<2, with: old))
            #expect(!next.sharesViewportRows(1..<3, with: old))
            #expect(next.sharesViewportRows(0..<2, with: old))
        }
    }

    @Test
    func aRewriteOfExactlyTheSameTextChangesTheBackingCells() throws {
        let old = try screen()
        var next = old
        _ = next.receive(Array("\u{1b}[2;1HMR12345678:2".utf8)[...])
        #expect(next.viewport() == old.viewport())
        #expect(!next.sharesViewportRows(1..<2, with: old))
        #expect(next.sharesViewportRows(2..<3, with: old))
        _ = next.receive(Array("\u{1b}[2K".utf8)[...])
        #expect(!next.sharesViewportRows(1..<2, with: old))
    }

    @Test
    func compareOnlyCorrespondingRowsOfCompatibleViewports() throws {
        let old = try screen()
        for bounds in [-1..<1, 0..<0, 0..<4, 1..<Int.max] {
            #expect(!old.sharesViewportRows(bounds, with: old))
        }
        var next = old
        _ = next.receive(Array("\r\nmore".utf8)[...])
        #expect(!next.sharesViewportRows(1..<2, with: old))
        next.scroll(by: 1)
        #expect(next.sharesViewportRows(0..<3, with: old))
        _ = next.receive(Array("\u{1b}[?1049h".utf8)[...])
        #expect(!next.sharesViewportRows(1..<2, with: old))
        next = old
        let taller = try #require(LiveSize(columns: 16, rows: 4))
        _ = next.resize(taller)
        #expect(!next.sharesViewportRows(1..<2, with: old))
    }
}
