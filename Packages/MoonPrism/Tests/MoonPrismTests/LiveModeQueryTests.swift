// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveModeQueryTests {
    private let csi = "\u{1b}["

    private func report(_ mode: String, _ value: Int) -> LiveEffect {
        .reply("\(csi)\(mode);\(value)$y")
    }

    @Test
    func repeatedQueriesReplyOnEachFinalByteAcrossEveryCut() throws {
        let parent = try terminal(4, 2, showing: "abcd")
        let request = csi + "?2004$p"
        let prefix = request + "\u{7}" + csi + "?2004h"
        let bytes = Array((prefix + request + request).utf8)
        let expected = [report("?2004", 2), .bell, report("?2004", 1), report("?2004", 1)]
        let count = request.utf8.count
        let ends = [count, count + 1, bytes.count - count, bytes.count]
        for cut in 0...bytes.count {
            var session = parent
            let due = ends.filter { $0 <= cut }.count
            #expect(session.receive(bytes[..<cut]) == Array(expected.prefix(due)))
            #expect(session.receive(bytes[cut...]) == Array(expected.dropFirst(due)))
            #expect(session.bracketedPaste)
            session.expectOutput("\u{301}X", exports: "abcd\u{301}X\n")
            #expect(session.viewportJoins == [false, true])
        }
        #expect(!parent.bracketedPaste)
    }

    @Test(arguments: [
        ("4", 2), ("?1", 2), ("?6", 2), ("?7", 1), ("?9", 2), ("?25", 1), ("?47", 2),
        ("?1000", 2),
        ("?1002", 2), ("?1003", 2), ("?1004", 2), ("?1006", 2), ("?1047", 2), ("?1049", 2),
        ("?2004", 2),
    ])
    func queriesFollowSetResetAndFullReset(mode: String, initial: Int) throws {
        var session = try terminal(8, 2)
        let command = csi + mode
        let query = command + "$p"
        session.expectOutput(query, effects: [report(mode, initial)])
        session.expectOutput(command + "h" + query, effects: [report(mode, 1)])
        session.expectOutput(command + "l" + query, effects: [report(mode, 2)])
        if initial == 2 { session.expectOutput(command + "h") }
        session.expectOutput("\u{1b}c" + query, effects: [.reset, report(mode, initial)])
    }

    @Test
    func automaticFocusReportsAreNotUserInput() throws {
        let parent = try terminal(5, 2, showing: "a\r\nb\r\nc\(csi)?1004")
        let enabled = parent.replay([
            .scroll(by: 1), .output("h"), .focus(false), .focus(false), .focus(true), .focus(true),
        ])
        enabled.check(
            effects: [[], [], [.reply("\u{1b}[O")], [], [.reply("\u{1b}[I")], []],
            scrolledBack: 1)
        let before = parent.replay([
            .focus(false), .output("h"), .focus(false), .focus(true), .output(csi + "?1004l"),
            .focus(false),
        ])
        before.check(effects: [[], [], [], [.reply("\u{1b}[I")], [], []], scrolledBack: 0)
    }

    @Test
    func focusSurvivesLaunchAndResetButReportsStopAtExit() throws {
        var session = LiveSession(size: try liveSize(8, 2))
        #expect(session.focus(false) == nil)
        try #require(session.start() == true)
        session.expectOutput(csi + "?1004h")
        #expect(session.focus(false) == nil)
        session.expectOutput("\u{1b}c" + csi + "?1004h", effects: [.reset])
        #expect(session.focus(true) == .reply(csi + "I"))
        try #require(session.end(.exited(0)) == true)
        #expect(session.focus(false) == nil)
    }

    @Test
    func reportsDistinguishUnknownModesAndKeepTheStartupReplyOrder() throws {
        var session = try terminal(12, 2)
        session.expectOutput(
            "\(csi)8$p\(csi)?1007$p\(csi)c\(csi)6n",
            effects: [
                report("8", 0), report("?1007", 0), .reply(csi + "?1;2c"), .reply(csi + "1;1R"),
            ])
        for name in ["?4", "1", "2004", "?1048", "?2026", "?65535", "0"] {
            session.expectOutput(csi + name + "$p", effects: [report(name, 0)])
        }
        session.expectOutput("\(csi)?0007$p", effects: [report("?7", 1)])
    }

    @Test
    func theActiveMouseProtocolAndPageDetermineReplies() throws {
        var session = try terminal(12, 2, showing: "\(csi)?1000;1006;1002;1049h")
        let query = "\(csi)?1000$p\(csi)?1002$p\(csi)?1003$p"
        session.expectOutput(
            query, effects: [report("?1000", 2), report("?1002", 1), report("?1003", 2)])
        #expect(session.wheelReport(lines: 1, column: 0, row: 0) == Array("\(csi)<64;1;1M".utf8))
        session.expectOutput(
            "\(csi)?1000l" + query,
            effects: [report("?1000", 2), report("?1002", 2), report("?1003", 2)])
        #expect(session.wheelReport(lines: 1, column: 0, row: 0) == nil)
        session.expectOutput(
            "\(csi)?47$p\(csi)?1047$p\(csi)?47l\(csi)?1049$p",
            effects: [report("?47", 1), report("?1047", 1), report("?1049", 2)])
    }

    @Test
    func keyEncodingAndRepliesObserveTheSameModeOnEachBranch() throws {
        let parent = try terminal(5, 2, showing: "a\r\nb\r\nc\(csi)?1")
        let up = LiveObservation.key(.up, admitted: false)
        let finish = LiveObservation.output("h\(csi)?1$p")
        let before = parent.replay([.scroll(by: 1), up, finish])
        let after = parent.replay([.scroll(by: 1), finish, up])
        let enabled = report("?1", 1)
        before.check(effects: [[], [.input([27, 91, 65])], [enabled]], scrolledBack: 1)
        after.check(effects: [[], [enabled], [.input([27, 79, 65])]], scrolledBack: 1)
        let sibling = parent.replay([.output("$"), up, .output("p")])
        sibling.check(effects: [[], [.input([27, 91, 65])], [report("?1", 2)]], scrolledBack: 0)
    }

    @Test
    func malformedQueriesAndOtherIntermediatesCannotRunCommands() throws {
        var session = try terminal(10, 2, showing: "abc")
        for body in [
            "$p", "?$p", "?1;7$p", "1:2$p", ">4$p", "?65536$p", "4$$p", "4$1p", "?1p",
            "?1$h", "6$n", "2$J", "4 $p",
        ] {
            session.expectOutput(csi + body, exports: "abc\n\n")
        }
        #expect(!session.applicationCursor)
        session.expectOutput("\(csi)?1$\u{18}p\(csi)?1$\u{1a}p", exports: "abcpp\n\n")
        session.expectOutput(
            "\u{1b}P\(csi)?1$p\u{1b}\\\(csi)4$\u{7}p", effects: [.bell, report("4", 2)])
        let limit = String(repeating: "0", count: 511) + "4$p"
        session.expectOutput(csi + "0" + limit + csi + limit, effects: [report("4", 2)])
    }
}
