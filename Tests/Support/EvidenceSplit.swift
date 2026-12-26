// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    func withEvidenceSplit(_ verify: (SharingSplit) async throws -> Void) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let shell = shellFixture(#"/bin/stty raw -echo && printf 'ready' && exec /bin/cat"#)
        let fixture = SelectionFixture(plan: shell.startingIn(home.path))
        defer { fixture.close() }
        let job = rawInputReader(in: home, bracketed: true)
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let view = split.human.terminal
        try await waitFor("two controlled PTYs") {
            view.string.hasPrefix("ready")
                && split.recipient.terminal.string.contains("input-ready")
        }
        try fixture.app.pressFocusPaneShortcut(in: split.window)
        try #require(split.window.firstResponder === view && view.clipboard === fixture.board)
        let search = NSPasteboard.withUniqueName()
        defer { search.releaseGlobally() }
        view.findPasteboard = search
        try await verify(split)
        await drainTerminalCallbacks()
        try #require(split.recipient.process.sendCount == 0)
        try #require(try Data(contentsOf: split.bytes).isEmpty)
    }
}

extension SharingSplit {
    func displayEvidence(_ body: String, until marker: String) async throws {
        let view = human.terminal
        let revision = human.liveRevision
        try #require(human.send(Array(("\u{1B}[H\u{1B}[2J" + body).utf8)))
        try await waitFor("a quiet controlled frame") {
            human.liveRevision != revision && view.displayedRevision == human.liveRevision
                && view.string.contains(marker)
        }
    }
}
