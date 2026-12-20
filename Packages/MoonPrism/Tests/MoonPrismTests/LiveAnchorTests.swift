// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LiveAnchorTests {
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
