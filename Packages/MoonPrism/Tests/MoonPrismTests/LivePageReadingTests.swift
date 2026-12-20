// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LivePageReadingTests {
    @Test
    func onlyWrittenColumnsCanCreateAReading() throws {
        for visibility in ["\u{1b}[?25h", "\u{1b}[?25l"] {
            var grid = try live("\u{1b}[2;4H" + visibility)
            guard case .empty = grid.captureViewport(byteLimit: .min) else {
                Issue.record("A blank viewport must be empty at every budget")
                return
            }
            _ = grid.receive([32])
            expectReading(grid, "\n    ")
        }
    }

    @Test
    func keepsPrintedEndingsAndMasksWideAndNarrowGlyphs() throws {
        let sample = "e\u{301}界  \u{1b}[3;3H\u{1b}[8m界x\u{1b}[28mZ \u{1b}[4;7H"
        let grid = try live(sample)
        expectReading(grid, "e\u{301}界  \n\n     Z ")
        let masked = try live("A\u{1b}[8m界")
        expectReading(masked, "A  ")
    }

    @Test
    func concealmentOfAnyPartMasksTheWholeGrapheme() throws {
        for (base, suffix, width) in [("e", "\u{301}", 1), ("☝", "🏽", 2), ("👩‍", "💻", 2)] {
            let hide = "\u{1b}[8m"
            let show = "\u{1b}[28m"
            let mask = String(repeating: " ", count: width)
            for text in [hide + base + show + suffix, base + hide + suffix + show] {
                let grid = try live(text + "X", rows: 1)
                let cells = grid.viewport()[0]
                #expect(cells.prefix(width).allSatisfy { $0.style.concealed })
                #expect(!cells[width].style.concealed)
                #expect(grid.export() == mask + "X\n")
                expectReading(grid, mask + "X")
            }
        }
    }

    @Test
    func viewportJoinsOnlyVisibleSoftWrapsAcrossHistory() throws {
        var grid = try live("12345678AB\r\nnext\r\nlive", rows: 3)
        expectReading(grid, "AB\nnext\nlive")
        grid.scroll(by: 1)
        expectReading(grid, "12345678AB\nnext")
        #expect(grid.scrolledBack == 1)
        #expect(grid.end(.exited(0)) == true)
        expectReading(grid, "12345678AB\nnext")
        #expect(grid.close() == true)
        guard case .unavailable = grid.captureViewport(byteLimit: .max) else {
            Issue.record("A closed session cannot supply another reading")
            return
        }
    }

    @Test
    func unoccupiedWideGlyphMarginsDoNotBecomeSpaces() throws {
        let grid = try live("abc界X\r\nabc 界", columns: 4)
        expectReading(grid, "abc界X\nabc 界")
    }

    @Test
    func excludesHiddenColumnsAndClippedWideGlyphs() throws {
        var grid = try live("main\u{1b}[?1049hA界more")
        let narrow = try #require(LiveSize(columns: 2, rows: 4))
        #expect(grid.resize(narrow) == true)
        expectReading(grid, "A")
        #expect(grid.export().hasPrefix("A界more"))
        let full = try #require(LiveSize(columns: 8, rows: 4))
        #expect(grid.resize(full) == true)
        expectReading(grid, "A界more")
    }

    private func live(_ sample: String, columns: Int = 8, rows: Int = 4) throws -> LiveSession {
        let size = try #require(LiveSize(columns: columns, rows: rows))
        var grid = LiveSession(size: size)
        try #require(grid.start() == true)
        #expect(grid.receive(Array(sample.utf8)[...]).isEmpty)
        return grid
    }

    private func expectReading(_ grid: LiveSession, _ expected: String) {
        let bytes = expected.utf8.count
        guard case .retained(let reading) = grid.captureViewport(byteLimit: bytes) else {
            Issue.record("Rejected an exact budget of \(bytes) bytes")
            return
        }
        #expect(reading.text.utf8.elementsEqual(expected.utf8))
        guard case .exceedsLimit = grid.captureViewport(byteLimit: bytes - 1) else {
            Issue.record("A smaller budget must reject the whole reading")
            return
        }
    }
}
