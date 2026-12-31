// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveResetTests {
    private let reset = "\u{1b}c"
    private let query = "\u{1b}[6n"
    private let home = LiveEffect.reply("\u{1b}[1;1R")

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
        var whole = try terminal(5, 2)
        #expect(whole.receive(bytes[...]) == expected)
        for cut in 0...bytes.count {
            var session = try terminal(5, 2)
            let count = ends.filter { $0 <= cut }.count
            #expect(session.receive(bytes[..<cut]) == Array(expected.prefix(count)), "Cut \(cut)")
            #expect(
                session.receive(bytes[cut...]) == Array(expected.dropFirst(count)), "Cut \(cut)")
        }
    }

    @Test
    func onlyAnExplicitCompletedResetClearsThePageAndRepeatedResetsStayDistinct() throws {
        var parent = try terminal(5, 2, showing: "X\u{1b}[3J")
        parent.expectOutput("\u{1b}[?1049h")
        parent.expectOutput("\u{1b}[?1049l")
        let clear = parent.read("\u{1b}]7501;state=clear\u{7}")
        #expect(clear == [.report(code: 7501, text: "state=clear")])
        #expect(parent.export() == "X\n\n")
        parent.expectOutput(query, effects: [.reply("\u{1b}[1;2R")])
        parent.expectOutput("\u{1b}")
        var child = parent
        child.expectOutput("c" + reset + query, effects: [.reset, .reset, home], exports: "\n\n")
        #expect(parent.export() == "X\n\n")
        parent.expectOutput("c", effects: [.reset])
        parent.expectOutput(query, effects: [home])
    }
}
