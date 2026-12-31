// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MoonRabbit

struct TerminalPastePolicyTests {
    @Test(arguments: [
        ("", false),
        ("plain text", false),
        ("one\ntwo", false),
        ("one\rtwo", true),
        ("one\r\ntwo", true),
        ("café 🐇\r", true),
    ])
    func addsApprovalForCarriageReturnsOnlyInOrdinaryMode(text: String, needsApproval: Bool) {
        let requirements = TerminalPastePolicy.additionalApproval(for: text)
        #expect(requirements.unbracketed == needsApproval)
        #expect(!requirements.bracketed)
    }

    @Test(arguments: ["", "x\u{1b}[201~", "x\u{7f}", "\u{85}", "\u{0}", "x\u{3}"])
    func rejectsUnexpectedControlsBeforeFraming(_ text: String) {
        for bracketed in [false, true] {
            #expect(TerminalPastePolicy.prepare(text, bracketed: bracketed, controls: []) == nil)
        }
    }

    @Test
    func onlyUnbracketedLineBreaksBecomeApprovedReturns() throws {
        let text = "one\ntwo\rthree\r\n\tfour 🐇"
        let cases: [(String, Bool, Set<UInt8>, String, Bool)] = [
            (text, false, [], "one\rtwo\rthree\r\tfour 🐇", true),
            (text, true, [], "\u{1b}[200~\(text)\u{1b}[201~", false),
            ("plain", false, [13], "plain", false),
        ]
        for (input, bracketed, controls, expected, approval) in cases {
            let paste = try #require(
                TerminalPastePolicy.prepare(input, bracketed: bracketed, controls: controls))
            #expect(
                paste.needsApproval == approval, "\(input.debugDescription), bracketed \(bracketed)"
            )
            #expect(paste.bytes == Array(expected.utf8))
        }
        #expect(TerminalPastePolicy.prepare("x\n", bracketed: false, controls: [13]) == nil)
        #expect(TerminalPastePolicy.prepare("x\t", bracketed: true, controls: [9]) == nil)
    }
}

struct TerminalClipboardRequestTests {
    @Test
    func recognizesSelectionsAndCanonicalUTF8Writes() {
        expectPolicy(
            TerminalClipboardRequest.init,
            (";?", .read(selection: "c")), ("psq01234567;?", .read(selection: "psq01234567")),
            ("c;", .write("")), (";8J+Qhw==", .write("🐇")), ("p;YQ==", .write("a")))
    }

    @Test(arguments: [
        "", "?", "c", "8;?", "z;YQ==", "c;?;", "c;;", "c;AA", "c;YR==", "c;/w==",
        "c;YQ==\n", "pc\u{1b};?", "p🐇;?", "CP;?",
    ])
    func rejectsUnrecognizedSelectionsOrMalformedWrites(_ text: String) {
        #expect(TerminalClipboardRequest(text) == nil)
    }
}

struct TerminalFileDropTests {
    @Test
    func onlyRemovesEntriesKnownToDifferFromEveryPastedEntry() {
        let pasted = TerminalFileDrop.EntryIdentity(volume: 1, file: 1)
        let other = TerminalFileDrop.EntryIdentity(volume: 1, file: 2)
        let otherVolume = TerminalFileDrop.EntryIdentity(volume: 2, file: 1)
        expectPolicy(
            TerminalFileDrop.shouldRemove,
            ((pasted, [pasted]), false), ((other, [pasted]), true),
            ((otherVolume, [pasted]), true), ((nil, [pasted]), false), ((other, nil), false))
    }

    @Test
    func quotesAbsolutePathsInDropOrder() {
        let paths = ["/tmp/Screenshot 1.png", #"/tmp/It's $5 \! 📸.jpeg"#]
        expectPolicy(
            TerminalFileDrop.pasteText,
            (paths, #"'/tmp/Screenshot 1.png' '/tmp/It'\''s $5 \! 📸.jpeg'"#),
            (["/tmp/'\u{301}.png"], "'/tmp/'\\''\u{301}.png'"),
            (["/tmp/last'"], #"'/tmp/last'\'''"#))
    }

    @Test(arguments: [
        [], ["relative.png"], ["/tmp/ok.png", "/tmp/a\nb.png"], ["/tmp/a\u{1F}b.png"],
        ["/tmp/a\u{7F}b.png"],
    ])
    func rejectsEmptyDropsAndPathsTheTerminalCannotPasteVerbatim(paths: [String]) {
        #expect(TerminalFileDrop.pasteText(for: paths) == nil)
    }
}
