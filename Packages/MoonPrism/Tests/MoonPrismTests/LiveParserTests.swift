// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

@testable import MoonPrism

private let esc = "\u{1b}"

extension LiveParser {
    mutating func tokens(for byte: UInt8) -> [LiveToken] {
        var result = [LiveToken]()
        accept(byte) { result.append($0) }
        return result
    }
}

private func parse(_ bytes: [UInt8]) -> [LiveToken] {
    var parser = LiveParser()
    var tokens = bytes.flatMap { parser.tokens(for: $0) }
    if let final = parser.finish() { tokens.append(final) }
    return tokens
}

private func parse(_ text: String) -> [LiveToken] {
    parse(Array(text.utf8))
}

@Test func liveParserBranchesAtEveryByteIncludingUTF8AndStringTerminators() {
    let bytes = Array("x⽕😃\r\(esc)D\(esc)[?25h\(esc)]2;🌙\(esc)\\\n".utf8)
    let expected: [LiveToken] = [
        .print("x"), .print("⽕"), .print("😃"), .control(13), .escape(68),
        .csi(prefix: 63, parameters: [25], final: 104), .osc(code: 2, text: "🌙", bell: false),
        .control(10),
    ]
    var parser = LiveParser()
    var prefix = [LiveToken]()
    for index in 0...bytes.count {
        var copy = parser
        var suffix = bytes[index...].flatMap { copy.tokens(for: $0) }
        if let final = copy.finish() { suffix.append(final) }
        #expect(prefix + suffix == expected)
        if index < bytes.count { prefix += parser.tokens(for: bytes[index]) }
    }
}

@Test func liveUTF8RecoveryKeepsTheNextInstructionAndDoesNotInventBytes() {
    var parser = LiveParser()
    #expect(parser.tokens(for: 0xf0).isEmpty)
    #expect(parser.tokens(for: 0x9f).isEmpty)
    var copy = parser
    #expect(copy.finish() == .print("�"))
    #expect(copy.finish() == nil)
    #expect(parser.tokens(for: 27) == [.print("�")])
    #expect(parser.tokens(for: 91).isEmpty)
    #expect(parser.tokens(for: 109) == [.csi(prefix: nil, parameters: [], final: 109)])
    let malformed: [[UInt8]] = [
        [0xc2, 0xc3, 0xb3], [0x80, 0xff], [0xe0, 0x80, 0x80], [0xed, 0xa0, 0x80],
        [0xe1, 0x80, 0x78], [0xf4, 0x90, 0x80, 0x80], [0xf5, 0xbf, 0x80, 0xbf],
        [0xc0, 0xaf, 0xd0], [0xf0, 0x8f], [0xf0, 0x90, 0x80, 0x80], [0xf4, 0x8f, 0xbf, 0xbf],
    ]
    for bytes in malformed {
        let expected = String(decoding: bytes, as: UTF8.self).unicodeScalars.map(LiveToken.print)
        #expect(parse(bytes) == expected)
    }
    #expect(parse("\u{80}\u{9b}ó\0\u{7f}") == [.print("ó")])
}

@Test func liveParserCancelsOrExecutesControlsWithoutPrintingEscapeTails() {
    #expect(
        parse("\(esc)(B\(esc))0\(esc)%G\(esc)#8!") == [
            .escape(66, bank: .g0), .escape(48, bank: .g1), .print("!"),
        ])
    #expect(parse("\(esc)(%0\(esc)*0\(esc)(A\(esc))\u{18}B") == [.print("B")])
    #expect(parse("\(esc)[1\(esc)[;9H") == [.csi(prefix: nil, parameters: [0, 9], final: 72)])
    #expect(parse("\(esc)[>0;1;c") == [.csi(prefix: 62, parameters: [0, 1, 0], final: 99)])
    #expect(
        parse("\(esc)[\u{7f}3\u{7}J") == [
            .control(7), .csi(prefix: nil, parameters: [3], final: 74),
        ])
    #expect(parse("\(esc)[12\u{18}a\(esc)Pxyz\u{1a}b") == [.print("a"), .print("b")])
    #expect(parse("\(esc)[!p\(esc)[1?m\(esc)[1 q\(esc)[#").isEmpty)
    #expect(parse("\(esc)[65535A") == [.csi(prefix: nil, parameters: [65535], final: 65)])
    #expect(parse("\(esc)[65536A").isEmpty)
    #expect(parse("\(esc)[\(String(repeating: ";", count: 64))m").isEmpty)
    #expect(parse("\(esc)[\(String(repeating: "0", count: 513))m!") == [.print("!")])
}

@Test func liveParserKeepsStructuredColorsSeparateFromCursorParameters() {
    let color = "\(esc)[38:2::0:15:240;48:5:123;4:3m"
    #expect(
        parse(color) == [
            .csi(prefix: nil, parameters: [38, 2, 0, 15, 240, 48, 5, 123, 4], final: 109)
        ])
    #expect(
        parse("\(esc)[4:0;48:2:0:1:3m") == [
            .csi(prefix: nil, parameters: [24, 48, 2, 0, 1, 3], final: 109)
        ])
    for invalid in ["1:2H", "38:2:1:1:2:3m", "31:1m", "48:5m", "38:2:1:2m", "4:6m", "4:?m"] {
        #expect(parse("\(esc)[\(invalid)").isEmpty)
    }
}

@Test func liveParserBoundsControlStringsAndDiscardsTheWholeMalformedPayload() {
    let st = esc + "\\"
    for kind in ["P", "^", "_", "X"] {
        let string = "\(esc)\(kind)text\u{7}more\(esc)[2Jtail\(st)!"
        #expect(parse(string) == [.print("!")])
    }
    #expect(parse("\(esc)]0;title;part\u{7}") == [.osc(code: 0, text: "title;part", bell: true)])
    #expect(parse("\(esc)]2;\(st)") == [.osc(code: 2, text: "", bell: false)])
    #expect(parse("\(esc)]1;unfinished").isEmpty)
    #expect(parse("\(esc)]empty\(st)\(esc)]a;title\u{7}").isEmpty)
    #expect(parse("\(esc)]2;foo\(esc)[6nbar\(st)!") == [.print("!")])
    #expect(parse("\(esc)]2;foo\(esc)\(st)!") == [.print("!")])
    let full = String(repeating: "x", count: 4094)
    #expect(parse("\(esc)]2;\(full)\(st)") == [.osc(code: 2, text: full, bell: false)])
    #expect(parse("\(esc)]2;\(full)excess\(st)!") == [.print("!")])
}

@Test func liveParserRejectsInvalidReportsAndDiscardsNestedStrings() {
    let st = esc + "\\"
    #expect(parse("\(esc)]2;unexpected\(esc)\u{7}!") == [.print("!")])
    #expect(parse("\(esc)]2;unexpected\u{9}\(st)!") == [.print("!")])
    #expect(parse("\(esc)]2;unexpected\u{9b}\(st)!") == [.print("!")])
    #expect(parse([27, 93, 50, 59, 0xc0, 7, 33]) == [.print("!")])
    let report = "\(esc)]2;inner\u{7}"
    let packet = "\(esc)P\(report)tail\(st)"
    #expect(parse("\(esc)]2;outer\(packet)hidden\(esc)[6n\u{7}!") == [.print("!")])
    #expect(parse("\(esc)P\(esc)P\(st)payload\(st)!") == [.print("!")])
    #expect(parse("\(esc)]2;outer\(report)hidden\u{7}!") == [.print("!")])
    let deep = String(repeating: "\(esc)P", count: 100)
    #expect(parse("\(deep)\(st)text\u{18}!") == [.print("!")])
}
