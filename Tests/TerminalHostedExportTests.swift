// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting

@testable import MoonRabbit

extension TerminalHostedAccessibilityTests {
    @Test(arguments: [false, true])
    func hostedExportWritesHistoryWithUnmodifiedCompletions(sameFile: Bool) async throws {
        let fixture = try HostedTerminal(setup: HostedExports.historySetup)
        let probe = try HostedExports(fixture, holdWrites: false).scoped()
        try await fixture.waitForOutput("ready")
        try #require(fixture.controller.activePane.session.hasScrollableHistory)
        try #require(fixture.left.terminal.columns < 160)
        try probe.capture(in: fixture, pane: fixture.left)
        try await fixture.submit("later", to: fixture.left, expecting: ["later"])
        try probe.capture(in: fixture, pane: fixture.left)
        try await fixture.submit("last", to: fixture.left, expecting: ["later", "last"])
        let first = probe.directory.appending(path: "first.txt")
        let second = sameFile ? first : probe.directory.appending(path: "second.txt")
        try probe.watch(fixture, pane: fixture.left)
        try probe.deliver(1, second)
        try probe.deliver(0, first)
        try probe.deferQuit()
        try await waitFor("both serial writes") { !probe.quitReplies.isEmpty }
        try #require(probe.quitReplies == [true])
        try probe.verifyFocus()
        try probe.expectHistory(first, second)
        try #require(try fixture.left.element.isFocused)
        probe.expectIdle()
    }

    @Test(arguments: [false, true])
    func hostedExportKeepsEachWindowsSnapshot(reverseWrites: Bool) async throws {
        let first = try HostedTerminal(setup: HostedExports.setup)
        let probe = try HostedExports(first).scoped()
        let alpha = try await probe.captureThenAdvance(first, "alpha")
        let second = try HostedTerminal(setup: HostedExports.setup, sharing: first.application)
        let bravo = try await probe.captureThenAdvance(second, "bravo")
        try probe.watch(second, pane: second.left, also: first)
        let older = probe.directory.appending(path: "alpha.txt")
        let newer = probe.directory.appending(path: "bravo.txt")
        try Data("original".utf8).write(to: older)
        try probe.expectFiles([older: Data("original".utf8)])
        try await probe.choose(1, newer)
        try probe.expectFiles([older: Data("original".utf8), newer: bravo])
        try #require(probe.choices.pendingIndices == [0])
        try await probe.choose(0, older)
        try probe.finishPair(
            in: reverseWrites ? (1, 0) : (0, 1), files: [older: alpha, newer: bravo])
        try first.host.checkIsolation()
    }

    @Test
    func hostedExportToSameFileKeepsLastAcceptanceAfterPaneClose() async throws {
        // Only the fixture scope should need to keep the app alive during these replies.
        let (probe, alpha, bravo) = try await pendingExportsAfterPaneClose()
        try probe.verifyFocus()
        let file = probe.directory.appending(path: "shared.txt")
        try await probe.choose(1, file)
        try probe.expectFiles([file: bravo])
        try await probe.choose(0, file)
        try probe.finishPair(in: (1, 0), files: [file: alpha])
    }

    private func pendingExportsAfterPaneClose() async throws -> (HostedExports, Data, Data) {
        let fixture = try HostedTerminal(setup: HostedExports.setup)
        let probe = try HostedExports(fixture).scoped()
        let alpha = try await probe.captureThenAdvance(fixture, "alpha")
        let right = try await fixture.split()
        try await fixture.submit("bravo", to: right, expecting: ["bravo"])
        let bravo = try probe.request(in: fixture, pane: right, commands: ["bravo"])
        try fixture.switchToLeft()
        try fixture.closeLeftPane(keeping: right)
        try await fixture.submit("later", to: right, expecting: ["bravo", "later"])
        try probe.watch(fixture, pane: right)
        return (probe, alpha, bravo)
    }

    @Test(arguments: [0, 1])
    func hostedExportCancellationLeavesTheOtherRevisionAlone(cancel: Int) async throws {
        let fixture = try HostedTerminal(setup: HostedExports.setup)
        let probe = try HostedExports(fixture).scoped()
        let early = try await probe.captureThenAdvance(fixture, "alpha")
        let late = try probe.request(in: fixture, pane: fixture.left, commands: ["alpha", "later"])
        try await fixture.submit("last", to: fixture.left, expecting: ["alpha", "later", "last"])
        let file = probe.directory.appending(path: "kept.txt")
        try #require(early != late)
        try probe.watch(fixture, pane: fixture.left)
        try await probe.choose(1, cancel == 1 ? nil : file)
        try probe.expectFiles(cancel == 1 ? [:] : [file: late])
        if cancel == 0 { try probe.deferQuit() } else { probe.expectNoWrite() }
        try await probe.choose(0, cancel == 0 ? nil : file)
        try #require(probe.started == [file])
        if cancel == 1 { try probe.deferQuit() }
        try #require(probe.quitReplies.isEmpty)
        try #require(probe.exports.isDeferringQuit)
        try probe.finish(0)
        #expect(probe.quitReplies == [true])
        try probe.expectFiles([file: cancel == 0 ? late : early])
        try #require(try fixture.left.element.isFocused)
        probe.expectIdle()
    }
}

extension HostedExports {
    fileprivate static let historySetup = """
        /usr/bin/jot 100
        printf '%0160d\\n' 0
        printf 'a\\033[8mhidden\\033[28mb  \\nready\\n'
        """

    fileprivate func expectHistory(_ first: URL, _ second: URL) throws {
        let numbers = (1...100).map(String.init).joined(separator: "\n")
        let wrapped = String(repeating: "0", count: 160)
        let text = "latest line\n\(numbers)\n\(wrapped)\na      b  \nready\n"
        var files = [second: Data((text + "fixture received later\n\n").utf8)]
        files[first] = Data((text + "\n").utf8)
        try expectFiles(files)
    }

    func captureThenAdvance(_ fixture: HostedTerminal, _ token: String) async throws
        -> Data
    {
        try await fixture.waitForOutput("🐇")
        try await fixture.submit(token, to: fixture.left, expecting: [token])
        let snapshot = try request(in: fixture, pane: fixture.left, commands: [token])
        try await fixture.submit("later", to: fixture.left, expecting: [token, "later"])
        return snapshot
    }

    func finishPair(in order: (Int, Int), files: [URL: Data], failures: UInt64 = 0) throws {
        try expectFiles(files)
        try deferQuit()
        try finish(order.0)
        #expect(quitReplies.isEmpty)
        #expect(exports.isDeferringQuit)
        try expectFiles(files)
        try finish(order.1)
        #expect(quitReplies == [true])
        try expectFiles(files)
        expectIdle(failures: failures)
    }
}
