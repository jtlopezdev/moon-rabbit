// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

/// Clipping can reveal unwritten cells before stored offscreen ink.
/// Compare a fresh text projection with the screen the reader sees.
struct LiveClippedTextTests {
    @Test(arguments: [
        ("A\tZ", "A"), ("A Z", "A "), ("\u{1b}[C界", ""), ("界Z", "界"),
        ("\u{1b}[8m界\u{1b}[mZ", "  "), ("A\u{1b}[8mB\u{1b}[mZ", "A "),
    ])
    func hiddenCellsDoNotLengthenTheVisibleRow(_ body: String, visible: String) throws {
        let wide = try #require(LiveSize(columns: 3, rows: 2))
        let narrow = try #require(LiveSize(columns: 2, rows: 2))
        let input = Array(("\u{1b}[?1049h" + body + "\r\nBC").utf8)
        var parent = LiveSession(size: wide)
        let started = parent.start()
        try #require(started)
        for byte in input {
            let replies = parent.receive([byte])
            #expect(replies.isEmpty)
        }
        if body.hasPrefix("A") { #expect(parent.export() == "A Z\nBC\n") }
        let branch = parent.replay([.resize(narrow)])
        #expect(branch.effects == [[]])
        try verifyVisibleRow(
            branch.state, visible, startsWide: body.contains("界") && !visible.isEmpty)
        #expect(branch.state.export() == parent.export())
        let restored = branch.state.replay([.resize(wide), .output(Array("\u{1b}[5n".utf8))])
        #expect(restored.effects == [[], [.reply(Array("\u{1b}[0n".utf8))]])
        #expect(restored.state.viewport() == parent.viewport())
        #expect(parent.size == wide)
    }

    private func verifyVisibleRow(_ page: LiveSession, _ visible: String, startsWide: Bool) throws {
        let first = try #require(page.textRows().first)
        #expect(page.viewportClips[0].end)
        #expect(first.text == visible)
        #expect(first.unused == (startsWide ? 0 : 2 - visible.count))
        #expect(first.startsWide == startsWide)
        #expect(!first.joined)
        guard case .retained(let reading) = page.captureViewport(byteLimit: 16) else {
            Issue.record("Failed to capture the visible rows")
            return
        }
        #expect(reading.text == visible + "\nBC")
    }

    @Test
    func onlyAnEditDiscardsTheStoredSuffix() throws {
        let wide = try #require(LiveSize(columns: 3, rows: 2))
        let narrow = try #require(LiveSize(columns: 2, rows: 2))
        var parent = LiveSession(size: wide)
        try #require(parent.start() == true)
        let clipped = parent.replay([
            .output(Array("\u{1b}[?1049hA\tZ\r\nBC".utf8)), .resize(narrow),
        ])
        #expect(clipped.effects == [[], []])
        try verifyVisibleRow(clipped.state, "A", startsWide: false)
        let edited = clipped.state.replay([
            .output(Array("\u{1b}[1;2H\u{1b}[P".utf8)), .resize(wide),
        ])
        #expect(edited.effects == [[], []])
        #expect(edited.state.textRows().map(\.text) == ["A", "BC"])
        #expect(!edited.state.viewportClips[0].end)
        #expect(clipped.state.export() == "A Z\nBC\n")
    }
}
