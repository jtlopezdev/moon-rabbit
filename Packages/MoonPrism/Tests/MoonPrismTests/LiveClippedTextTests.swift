// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Clipping can reveal unwritten cells before stored offscreen ink.
/// Compare a fresh text projection with the screen the reader sees.
struct LiveClippedTextTests {
    @Test
    func rowProjectionPreservesLiteralSpellingMasksAndGapsAcrossReads() throws {
        let size = try liveSize(32, 2)
        let first = "ID 17 é e\u{301} 🐇"
        let expected = [first + "       x ", "界 ✓"]
        let input = first + "\u{1b}[3C\u{1b}[8mX界Y\u{1b}[0mx \r\n界 ✓\u{1b}[5n"
        let bytes = Array(input.utf8)
        let parent = try terminal(size)
        for cut in 0...bytes.count {
            let result = parent.replay([
                .output(Array(bytes[..<cut])), .output(Array(bytes[cut...])),
            ])
            #expect(result.effects.flatMap { $0 } == [.reply("\u{1b}[0n")])
            try checkSpelling(result.state, expected)
        }
        #expect(parent.textRows().allSatisfy { $0.text.isEmpty })
        #expect(parent.viewportContent == [[], []])
        #expect(parent.viewport().map(\.count) == [32, 32])
    }

    private func checkSpelling(_ state: LiveSession, _ expected: [String]) throws {
        let body = expected.joined(separator: "\n")
        #expect(state.textRows().map { Array($0.text.utf8) } == expected.map { Array($0.utf8) })
        #expect(state.export().utf8.elementsEqual((body + "\n").utf8))
        guard case .retained(let reading) = state.captureViewport(byteLimit: body.utf8.count) else {
            Issue.record("Expected the exact two visible lines")
            return
        }
        #expect(reading.text.utf8.elementsEqual(body.utf8))
        #expect(state.textRows()[1].startsWide)
        #expect(state.viewportContent[1].map(\.width) == [2, 0, 1, 1])
    }

    @Test(arguments: [
        ("A\tZ", "A"), ("A Z", "A "), ("\u{1b}[C界", ""), ("界Z", "界"),
        ("\u{1b}[8m界\u{1b}[mZ", "  "), ("A\u{1b}[8mB\u{1b}[mZ", "A "),
    ])
    func hiddenCellsDoNotLengthenTheVisibleRow(_ body: String, visible: String) throws {
        let wide = try liveSize(3, 2)
        let narrow = try liveSize(2, 2)
        let input = Array(("\u{1b}[?1049h" + body + "\r\nBC").utf8)
        var parent = try terminal(wide)
        let clipped = parent.replay([.output(input), .resize(narrow)])
        #expect(clipped.effects == [[], []])
        for byte in input {
            let replies = parent.receive([byte])
            #expect(replies.isEmpty)
        }
        if body.hasPrefix("A") { #expect(parent.export() == "A Z\nBC\n") }
        let branch = parent.replay([.resize(narrow)])
        #expect(branch.effects == [[]])
        for state in [clipped.state, branch.state] {
            try verifyVisibleRow(state, visible, startsWide: body.contains("界") && !visible.isEmpty)
            #expect(state.export() == parent.export())
        }
        #expect(clipped.state.viewport() == branch.state.viewport())
        verifySuffixRemoval(clipped.state, wide: wide, remaining: body.hasPrefix("A") ? "A" : "")
        #expect(clipped.state.export() == parent.export())
        let restored = branch.state.replay([.resize(wide), .output("\u{1b}[5n")])
        #expect(restored.effects == [[], [.reply("\u{1b}[0n")]])
        #expect(restored.state.viewport() == parent.viewport())
        #expect(parent.size == wide)
    }

    private func verifyVisibleRow(_ page: LiveSession, _ visible: String, startsWide: Bool) throws {
        let first = try #require(page.textRows().first)
        #expect(page.viewportClips[0].end)
        let prefix = page.viewportContent[0]
        #expect(prefix == Array(page.viewport()[0].prefix(prefix.count)))
        #expect(prefix.count == (visible.isEmpty ? 1 : 2))
        #expect(first.text == visible)
        #expect(page.document.text(in: 0..<2)?.text == visible + "\nBC")
        #expect(first.unused == (startsWide ? 0 : 2 - visible.count))
        #expect(first.startsWide == startsWide)
        #expect(!first.joined)
        guard case .retained(let reading) = page.captureViewport(byteLimit: 16) else {
            Issue.record("Failed to capture the visible rows")
            return
        }
        #expect(reading.text == visible + "\nBC")
    }

    private func verifySuffixRemoval(_ clipped: LiveSession, wide: LiveSize, remaining: String) {
        let edited = clipped.replay([
            .output("\u{1b}[1;2H\u{1b}[P"), .resize(wide),
        ])
        #expect(edited.effects == [[], []])
        #expect(edited.state.textRows().map(\.text) == [remaining, "BC"])
        #expect(!edited.state.viewportClips[0].end)
    }
}
