// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

@testable import MoonPrism

struct LiveCSIParameterTests {
    private let csi = "\u{1b}["

    @Test
    func privatePrefixCountsTowardTheByteLimitButDoesNotAddAField() {
        let full = "<;" + String(repeating: "0", count: 501) + "7;;65535;"
        #expect(full.utf8.count == 512)
        let input = "\(csi)=c\(csi)\(full)M\(csi)\(full)0M!"
        var parser = LiveParser()
        let tokens = input.utf8.flatMap { parser.tokens(for: $0) }
        #expect(
            tokens == [
                .csi(prefix: 61, parameters: [], final: 99),
                .csi(prefix: 60, parameters: [0, 7, 0, 65_535, 0], final: 77),
                .print("!"),
            ])
    }

    @Test
    func parameterLimitCountsEmptyFieldsAndNormalizedColorComponents() throws {
        // Both forms yield 64 values. One extra empty field rejects the whole command.
        let plain = String(repeating: ";", count: 63) + "31"
        let color = String(repeating: ";", count: 59) + "38:2::1:2:3"
        var session = try terminal(5, 1)
        session.expectOutput("\(csi)\(plain)mA\(csi);\(color)mB")
        session.expectOutput("\(csi)\(color)mC\(csi)\(plain);mD", exports: "ABCD\n")
        let red = LiveColor.indexed(1)
        let rgb = LiveColor.rgb(1, 2, 3)
        #expect(session.viewportContent[0].map(\.style.foreground) == [red, red, rgb, rgb])
    }

    @Test(arguments: ["?1;?2004", "?1;;65536", "?1;4:2", "?1;65535;>"])
    func malformedTailRejectsTheEntireModeChange(_ body: String) throws {
        var session = try terminal(4, 1)
        session.expectOutput("\(csi)\(body)hX\(csi)?6n", effects: [.reply(csi + "?1;2R")])
        #expect(!session.applicationCursor && !session.bracketedPaste)
        #expect(session.export() == "X\n")
    }

    @Test
    func mixedRenditionAndInterruptedInvalidCommandRespectEveryFeedBoundary() throws {
        let paint = "\(csi)1;;48;5;9;38:2::1:2:3;4:3mA"
        let throughBell = paint + "\(csi)0;3\u{7}"
        let bytes = Array((throughBell + ";4:6;8mB\(csi)6n").utf8)
        let effects = [LiveEffect.bell, .reply(csi + "1;3R")]
        let ends = [throughBell.utf8.count, bytes.count]
        var style = LiveStyle()
        style.background = .indexed(9)
        style.foreground = .rgb(1, 2, 3)
        style.underline = true
        let expected = [LiveCell(text: "A", style: style), LiveCell(text: "B", style: style)]
        let initial = try terminal(4, 1)
        for cut in 0...bytes.count {
            var session = initial
            let due = ends.filter { $0 <= cut }.count
            #expect(session.receive(bytes[..<cut]) == Array(effects.prefix(due)))
            #expect(session.receive(bytes[cut...]) == Array(effects.dropFirst(due)))
            #expect(session.viewportContent == [expected], "Split at byte \(cut)")
        }
    }
}
