// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MoonRabbit

struct TerminalClipboardRequestTests {
    @Test
    func recognizesSelectionsAndCanonicalUTF8Writes() {
        #expect(TerminalClipboardRequest(";?") == .read(selection: "c"))
        #expect(TerminalClipboardRequest("psq01234567;?") == .read(selection: "psq01234567"))
        #expect(TerminalClipboardRequest("c;") == .write(""))
        #expect(TerminalClipboardRequest(";8J+Qhw==") == .write("🐇"))
        #expect(TerminalClipboardRequest("p;YQ==") == .write("a"))
    }

    @Test(arguments: [
        "", "?", "c", "8;?", "z;YQ==", "c;?;", "c;;", "c;AA", "c;YR==", "c;/w==",
        "c;YQ==\n", "pc\u{1b};?", "p🐇;?", "CP;?",
    ])
    func rejectsUnrecognizedSelectionsOrMalformedWrites(_ text: String) {
        #expect(TerminalClipboardRequest(text) == nil)
    }
}
