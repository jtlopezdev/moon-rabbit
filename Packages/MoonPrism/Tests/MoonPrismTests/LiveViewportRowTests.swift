// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveViewportRowTests {
    private func screen() throws -> LiveSession {
        try terminal(16, 3, showing: "ready\r\nMR12345678:2\r\nTimer 1")
    }

    @Test
    func unrelatedUpdatesKeepTheSelectedRowsAtEveryReadBoundary() throws {
        let old = try screen()
        let update = Array("\rTimer 2\u{1b}[5n".utf8)
        for cut in 0...update.count {
            var next = old
            let replies = next.receive(update[..<cut]) + next.receive(update[cut...])
            #expect(replies == [.reply("\u{1b}[0n")])
            #expect(next.sharesViewportRows(0..<2, with: old))
            #expect(!next.sharesViewportRows(1..<3, with: old))
            #expect(next.sharesViewportRows(0..<2, with: old))
        }
    }

    @Test
    func rowSharingRequiresTheSameCellsAtCorrespondingViewportPositions() throws {
        let old = try screen()
        for bounds in [-1..<1, 0..<0, 0..<4, 1..<Int.max] {
            #expect(!old.sharesViewportRows(bounds, with: old))
        }
        var next = old
        next.read("\u{1b}[2;1HMR12345678:2")
        #expect(next.viewport() == old.viewport())
        #expect(!next.sharesViewportRows(1..<2, with: old))
        #expect(next.sharesViewportRows(2..<3, with: old))
        next.read("\u{1b}[2K")
        #expect(!next.sharesViewportRows(1..<2, with: old))
        next = old
        next.read("\r\nmore")
        #expect(!next.sharesViewportRows(1..<2, with: old))
        next.scroll(by: 1)
        #expect(next.sharesViewportRows(0..<3, with: old))
        next.read("\u{1b}[?1049h")
        #expect(!next.sharesViewportRows(1..<2, with: old))
        next = old
        _ = next.resize(try liveSize(16, 4))
        #expect(!next.sharesViewportRows(1..<2, with: old))
    }
}
