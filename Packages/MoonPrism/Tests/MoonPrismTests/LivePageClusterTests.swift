// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LivePageClusterTests {
    @Test
    func joiningSurvivesAResizeBetweenUnicodeScalars() throws {
        for (start, end) in [("e", "\u{301}"), ("❤", "\u{fe0f}"), ("☝", "🏽"), ("👩‍", "💻")] {
            for (columns, rows) in [(4, 3), (5, 2), (3, 1)] {
                var uninterrupted = try session()
                var interrupted = uninterrupted
                send(start + end, to: &uninterrupted)
                send(start, to: &interrupted)
                let next = try #require(LiveSize(columns: columns, rows: rows))
                #expect(uninterrupted.resize(next) == true)
                #expect(interrupted.resize(next) == true)
                send(end, to: &interrupted)
                #expect(interrupted.viewport() == uninterrupted.viewport())
                #expect(interrupted.cursor?.column == uninterrupted.cursor?.column)
                #expect(Array(interrupted.export().utf8) == Array(uninterrupted.export().utf8))
            }
        }
    }

    @Test
    func aSurvivingGlyphCanLandOnThePreviousRow() throws {
        var grid = try session()
        send("ABCD\u{1b}[1;2He", to: &grid)
        let next = try #require(LiveSize(columns: 2, rows: 2))
        #expect(grid.resize(next) == true)
        send("\u{301}", to: &grid)
        #expect(grid.viewport()[0][1].text == "e\u{301}")
        #expect(grid.export() == "Ae\u{301}CD\n")
        #expect(grid.cursor?.row == 1 && grid.cursor?.column == 0)
    }

    @Test
    func motionOrAClippedGlyphEndsTheCluster() throws {
        for start in ["e\u{1b}[1;2H", "e\r\ne\u{1b}[He", "\u{1b}[?1049hAee"] {
            var grid = try session()
            send(start, to: &grid)
            let next = try #require(LiveSize(columns: 2, rows: 1))
            #expect(grid.resize(next) == true)
            let before = grid.export()
            send("\u{301}", to: &grid)
            #expect(grid.export() == before)
        }
    }

    private func session() throws -> LiveSession {
        var grid = LiveSession(size: try #require(LiveSize(columns: 4, rows: 2)))
        try #require(grid.start() == true)
        return grid
    }

    private func send(_ text: String, to grid: inout LiveSession) {
        for byte in text.utf8 {
            #expect(grid.receive([byte]).isEmpty)
        }
    }
}
