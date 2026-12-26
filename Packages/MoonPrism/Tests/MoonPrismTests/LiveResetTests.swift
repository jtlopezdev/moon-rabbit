// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LiveResetTests {
    private let reset = "\u{1b}c"
    private let query = "\u{1b}[6n"
    private let home = LiveEffect.reply(Array("\u{1b}[1;1R".utf8))

    private func running() throws -> LiveSession {
        var session = LiveSession(size: try #require(LiveSize(columns: 5, rows: 2)))
        try #require(session.start() == true)
        return session
    }

    @Test(arguments: ["\u{7}", "\u{1b}\\"])
    func resetAndReportsBelongToTheirCompletingBytes(terminator: String) throws {
        let blocked = "\u{1b}]7501;state=blocked" + terminator
        let done = "\u{1b}]7501;state=done" + terminator
        let bytes = Array((blocked + reset + done + query).utf8)
        let resetEnd = blocked.utf8.count + reset.utf8.count
        let ends = [blocked.utf8.count, resetEnd, resetEnd + done.utf8.count, bytes.count]
        let expected: [LiveEffect] = [
            .report(code: 7501, text: "state=blocked"), .reset,
            .report(code: 7501, text: "state=done"), home,
        ]
        var whole = try running()
        #expect(whole.receive(bytes[...]) == expected)
        for cut in 0...bytes.count {
            var session = try running()
            let count = ends.filter { $0 <= cut }.count
            #expect(session.receive(bytes[..<cut]) == Array(expected.prefix(count)), "Cut \(cut)")
            #expect(
                session.receive(bytes[cut...]) == Array(expected.dropFirst(count)), "Cut \(cut)")
        }
    }

    @Test
    func onlyTheFinalByteResetsAndRepeatedResetsStayDistinct() throws {
        var parent = try running()
        #expect(parent.read("X").isEmpty)
        #expect(parent.read("\u{1b}").isEmpty)
        var child = parent
        #expect(child.read("c" + reset + query) == [.reset, .reset, home])
        #expect(child.export() == "\n\n")
        #expect(parent.export() == "X\n\n")
        #expect(parent.read("c") == [.reset])
        #expect(parent.read(query) == [home])
    }

    @Test
    func explicitClearAndViewportChangesAreNotTerminalResets() throws {
        var session = try running()
        #expect(session.read("X\u{1b}[3J").isEmpty)
        #expect(session.read("\u{1b}[?1049h").isEmpty)
        #expect(session.read("\u{1b}[?1049l").isEmpty)
        let clear = session.read("\u{1b}]7501;state=clear\u{7}")
        #expect(clear == [.report(code: 7501, text: "state=clear")])
        #expect(session.export() == "X\n\n")
        #expect(session.read(query) == [.reply(Array("\u{1b}[1;2R".utf8))])
    }
}
