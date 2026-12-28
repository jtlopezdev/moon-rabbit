// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

@MainActor
final class HostedExports {
    struct Choice: Equatable {
        let owner: ObjectIdentifier
        let previous: URL?

        init(_ window: NSWindow, previous: URL? = nil) {
            owner = ObjectIdentifier(window)
            self.previous = previous
        }
    }

    static let setup = "printf 'e\u{301}🐇  \\n'"
    let choices: ReplyQueue<Choice, URL?>
    let writes: ReplyQueue<URL, Void>
    let recoveries: ReplyQueue<ObjectIdentifier?, Bool>
    let exports: TerminalScrollbackExports
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private(set) var started: [URL] = []
    private(set) var quitReplies: [Bool] = []
    private var observations: [(watch: FocusWatch, stop: () -> Void)] = []

    init(_ fixture: HostedTerminal, holdWrites: Bool = true) throws {
        exports = fixture.application.scrollbackExports
        choices = try ReplyQueue(in: fixture.host)
        writes = try ReplyQueue(in: fixture.host)
        recoveries = try ReplyQueue(in: fixture.host)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        exports.chooseDestination = { [choices] window, previous, reply in
            choices.capture(Choice(window, previous: previous), reply: reply)
        }
        exports.offerRecovery = { [recoveries] _, window, retry in
            recoveries.capture(window.map(ObjectIdentifier.init)) { if $0 { retry() } }
        }
        guard holdWrites else { return }
        let write = exports.writeFile
        // Delay the real result only after the serial writer returns to the main actor.
        exports.writeFile = { [weak self, writes] bytes, url, complete in
            self?.started.append(url)
            write(bytes, url) { result in
                writes.capture(url) { complete(result) }
            }
        }
    }

    func close() {
        for observation in observations.reversed() { observation.stop() }
        do {
            try FileManager.default.removeItem(at: directory)
        } catch {
            Issue.record(error)
        }
    }

    func watch(_ fixture: HostedTerminal, pane: HostedPane, also other: HostedTerminal? = nil)
        throws
    {
        if let other {
            observations.append(try other.observeFocus(in: other.left))
        }
        observations.append(try fixture.observeFocus(in: pane, requireActiveWindow: true))
        try verifyFocus()
    }

    func verifyFocus() throws {
        try #require(!observations.isEmpty)
        for observation in observations { try observation.watch.verify() }
    }

    func deliver(_ index: Int, _ destination: URL?) throws {
        try choices.respond(to: index, with: destination)
        try verifyFocus()
    }

    func finish(_ index: Int) throws {
        try writes.respond(to: index, with: ())
        try verifyFocus()
    }

    func capture(in fixture: HostedTerminal, pane: HostedPane) throws {
        let app = fixture.application
        try #require(app.scrollbackExports === exports)
        try #require(app.activeController === fixture.controller)
        try #require(try pane.element.isFocused)
        let session = try #require(fixture.controller.focusedCommandSession)
        try #require(session === pane.terminal.fileSession)
        let root = app.makeMenu(windowMenu: app.makeWindowMenu())
        let item = try #require(
            root.item(withTitle: "File")?.submenu?.item(withTitle: "Export Scrollback…"))
        try #require(!fixture.window.canPresentSheet && !app.validateMenuItem(item))
        let before = choices.requests
        // Start at the production snapshot boundary. No hidden window can present a save panel.
        exports.capture(from: session, in: fixture.window, log: app.copyActivity?.runtime)
        try #require(choices.requests == before + [Choice(fixture.window)])
        try #require(try pane.element.isFocused)
        expectNoWrite()
    }

    func request(in fixture: HostedTerminal, pane: HostedPane, commands: [String]) throws -> Data {
        let lines = ["latest line", "e\u{301}🐇  "] + commands.map { "fixture received " + $0 }
        let rows = pane.terminal.rows
        try #require(rows > lines.count)
        try #require(lines.allSatisfy { $0.utf16.count < pane.terminal.columns })
        let blanks = String(repeating: "\n", count: rows - lines.count)
        try capture(in: fixture, pane: pane)
        return Data((lines.joined(separator: "\n") + "\n" + blanks).utf8)
    }

    func choose(_ index: Int, _ destination: URL?) async throws {
        let accepted = started + [destination].compactMap { $0 }
        try deliver(index, destination)
        try #require(started == accepted)
        try await waitFor("atomic write to finish") { self.writes.requests.count >= accepted.count }
        try verifyFocus()
        try #require(writes.requests == accepted)
    }

    func deferQuit() throws {
        let deferred = exports.deferQuitIfWriting { [weak self] saved in
            self?.quitReplies.append(saved)
        }
        try #require(deferred)
        try #require(exports.isDeferringQuit)
    }

    func expectNoWrite() {
        #expect(!exports.isDeferringQuit)
        #expect(!exports.deferQuitIfWriting { _ in Issue.record("Stray export deferred quit") })
    }

    func expectIdle(failures: UInt64 = 0) {
        expectNoWrite()
        #expect(exports.failedWriteCount == failures)
        #expect(choices.pendingIndices.isEmpty)
        #expect(writes.pendingIndices.isEmpty)
        #expect(recoveries.pendingIndices.isEmpty)
        #expect(recoveries.requests.count == Int(failures))
    }

    func expectFiles(_ files: [URL: Data]) throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(names.sorted() == files.keys.map(\.lastPathComponent).sorted())
        for (url, expected) in files {
            let actual = try Data(contentsOf: url)
            #expect(actual == expected, "Wrong bytes for \(url.lastPathComponent)")
        }
    }
}
