// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension PrismSession {
    func verifyRecordedInput(_ expected: Data, writes: Int, at file: URL) async throws {
        // The child can log a byte before DispatchIO reports its completion.
        // Observe both sides before the test is allowed to send another key.
        try await waitFor("the completed PTY writes and the child's input") {
            guard self.writer.isIdle else { return false }
            return (try? Data(contentsOf: file).count) ?? -1 >= expected.count
        }
        try #require(try Data(contentsOf: file) == expected)
        try #require(process.total == expected.count)
        try #require(process.sendCount == writes)
    }
}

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

/// Only tests which actually keep or share a passage need the installed app menus.
@MainActor
protocol FindEvidenceSource {
    var human: PrismSession { get }
}

extension SharingSplit: FindEvidenceSource {}

struct HostedFindSplit: FindEvidenceSource {
    let app: HostedCommandWindow
    let human: PrismSession
    let recipient: PrismSession
    var window: TerminalWindow { app.window }
}

extension TerminalWindowTests {
    func withHostedFindSplit(_ verify: (HostedFindSplit) async throws -> Void) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let shell = shellFixture(#"/bin/stty raw -echo && printf 'ready' && exec /bin/cat"#)
        let app = try HostedCommandWindow(shell.startingIn(home.path), makeSession: startupSession)
        defer { app.close() }
        let human = try #require(app.controller.activePane.session as? PrismSession)
        try app.split(.right, launching: rawInputReader(in: home, bracketed: true))
        let recipient = try #require(app.controller.activePane.session as? PrismSession)
        try #require(
            recipient !== human && human.terminal.clipboard === recipient.terminal.clipboard)
        try await waitFor("two controlled PTYs") {
            human.terminal.string.hasPrefix("ready")
                && recipient.terminal.string.contains("input-ready")
        }
        try app.focusOtherPane()
        try #require(app.window.firstResponder === human.terminal)
        try await verify(HostedFindSplit(app: app, human: human, recipient: recipient))
        await drainTerminalCallbacks()
        try #require(recipient.process.sendCount == 0)
        try #require(try Data(contentsOf: home.appending(path: "bytes")).isEmpty)
    }
}

extension FindEvidenceSource {
    func findEvidence(_ query: String, forward: Bool) {
        let view = human.terminal
        view.findPasteboard.clearContents()
        #expect(view.findPasteboard.setString(query, forType: .string))
        let item = NSMenuItem()
        item.tag = Int((forward ? NSFindPanelAction.next : .previous).rawValue)
        view.performFindPanelAction(item)
    }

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
