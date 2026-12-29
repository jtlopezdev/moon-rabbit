// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismSharedInsertionDeliversBracketedTextOnly() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        let plan = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let app = try HostedCommandWindow(plan, makeSession: { _ in session })
        defer { app.close() }
        try await waitFor("the foreground reader") {
            session.terminal.string.contains("input-ready")
        }
        let board = session.terminal.clipboard
        try #require(board.name != .general)
        let before = board.changeCount
        let sends = session.process.sendCount
        let insert = try #require(session.prepareSharedInsertion())
        #expect(session.process.sendCount == sends)
        try #require(insert("Why?\nCafé 🐇"))
        #expect(!insert("again"))
        #expect(session.process.sendCount == sends + 1)
        #expect(board.changeCount == before)
        try app.type("x", in: session.terminal)
        let expected = Data("\u{1b}[200~Why?\nCafé 🐇\u{1b}[201~x".utf8)
        try await verifyPastedBytes(expected, at: home.appending(path: "bytes"))
    }

    @Test(arguments: [true, false])
    func prismSharedInsertionRefusesShellAndUnbracketedJobs(shell: Bool) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        let reader = rawInputReader(in: home, bracketed: shell)
        let plan = shell ? reader : sharedForegroundReader(reader)
        let app = try HostedCommandWindow(plan, makeSession: { _ in session })
        defer { app.close() }
        try await waitFor("the raw reader") { session.terminal.string.contains("input-ready") }
        try #require(session.process.foregroundJob()?.isShell == shell)
        try #require(session.bracketedPaste == shell)
        try #require(session.terminal.window?.firstResponder === session.terminal)
        let sends = session.process.sendCount
        #expect(session.prepareSharedInsertion() == nil)
        #expect(session.process.sendCount == sends)
        try app.type("x", in: session.terminal)
        try await verifyPastedBytes(Data("x".utf8), at: home.appending(path: "bytes"))
    }

    @Test
    func prismSharedInsertionRechecksFocusAndPolicy() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        let plan = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let app = try HostedCommandWindow(plan, makeSession: { _ in session })
        defer { app.close() }
        try await waitFor("the foreground reader") {
            session.terminal.string.contains("input-ready")
        }
        session.attention.receive(status: "state=done", job: nil)
        let sends = session.process.sendCount
        let insert = try #require(session.prepareSharedInsertion())
        #expect(!insert(""))
        #expect(!insert("\u{1b}[201~"))
        #expect(!insert(String(repeating: "a", count: PrismWriter.byteLimit)))
        try checkSharedInsertionFocus(in: session, insert: insert)
        session.dataReceived(slice: Array("\u{1b}[?2004l".utf8)[...])
        try #require(!session.bracketedPaste)
        #expect(!insert("unsafe\n"))
        #expect(session.terminal.window?.attachedSheet == nil)
        #expect(session.process.sendCount == sends)
        #expect(session.attentionEpisodes[.resultReady] != nil)
        try app.type("x", in: session.terminal)
        try await verifyPastedBytes(Data("x".utf8), at: home.appending(path: "bytes"))
    }

    private func checkSharedInsertionFocus(
        in session: PrismSession, insert: @MainActor (String) -> Bool
    ) throws {
        let window = try #require(session.terminal.window)
        let active = session.isActivePane
        session.isActivePane = { false }
        #expect(session.prepareSharedInsertion() == nil)
        #expect(!insert("inactive"))
        session.isActivePane = active
        try #require(window.makeFirstResponder(nil))
        #expect(session.prepareSharedInsertion() == nil)
        #expect(!insert("unfocused"))
        try #require(window.makeFirstResponder(session.terminal))
        let targets = session.targets
        session.targets = TerminalInputTargets(foregroundJob: { nil })
        #expect(session.prepareSharedInsertion() == nil)
        #expect(!insert("unknown"))
        session.targets = targets
        try #require(session.prepareSharedInsertion() != nil)
    }

    @Test
    func prismSharedInsertionRefusesToQueueBehindEarlierInput() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        let plan = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let app = try HostedCommandWindow(plan, makeSession: { _ in session })
        defer { app.close() }
        try await waitFor("the foreground reader") {
            session.terminal.string.contains("input-ready")
        }
        let insert = try #require(session.prepareSharedInsertion())
        let sends = session.process.sendCount
        // Pause a previous write between admission and drain.
        try #require(session.writer.admit(Array("a".utf8)))
        #expect(!insert("private"))
        #expect(session.process.sendCount == sends)
        try app.type("x", in: session.terminal)
        try await verifyPastedBytes(Data("ax".utf8), at: home.appending(path: "bytes"))
    }

    @Test
    func prismSharedInsertionRequiresTheLiveViewport() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        let plan = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let app = try HostedCommandWindow(plan, makeSession: { _ in session })
        defer { app.close() }
        try await waitFor("the foreground reader") {
            session.terminal.string.contains("input-ready")
        }
        let output = String(repeating: "history\r\n", count: session.terminal.rows + 1)
        session.dataReceived(slice: Array(output.utf8)[...])
        let insert = try #require(session.prepareSharedInsertion())
        let sends = session.process.sendCount
        session.scroll(by: 1)
        try #require(session.isScrolledBack)
        #expect(session.prepareSharedInsertion() == nil)
        #expect(!insert("private"))
        #expect(session.isScrolledBack)
        #expect(session.process.sendCount == sends)
        session.scroll(by: .min)
        let fresh = try #require(session.prepareSharedInsertion())
        try #require(fresh("live"))
        let expected = Data("\u{1b}[200~live\u{1b}[201~".utf8)
        try await verifyPastedBytes(expected, at: home.appending(path: "bytes"))
    }

    @Test
    func prismSharedInsertionRefusesSheetAndClosedSession() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        let plan = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let app = AppFixture(plan) { _ in session }
        defer { app.close() }
        try await waitFor("the raw reader") { session.terminal.string.contains("input-ready") }
        let window = try #require(session.terminal.window)
        let insert = try #require(session.prepareSharedInsertion())
        let sends = session.process.sendCount
        let alert = NSAlert()
        alert.beginSheetModal(for: window, completionHandler: nil)
        let sheet = try #require(window.attachedSheet)
        #expect(session.prepareSharedInsertion() == nil)
        #expect(!insert("behind a sheet"))
        #expect(session.process.sendCount == sends)
        window.endSheet(sheet)
        try await waitFor("sheet dismissal") { window.attachedSheet == nil }
        try #require(window.makeFirstResponder(session.terminal))
        let fresh = try #require(session.prepareSharedInsertion())
        session.close()
        #expect(session.prepareSharedInsertion() == nil)
        #expect(!fresh("after close"))
        #expect(session.process.sendCount == sends)
    }

    @Test
    func prismSharedInsertionRejectsReplacedJob() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        let plan = sharedForegroundReader(
            rawInputReader(in: home, bracketed: true), replacing: true)
        let app = try HostedCommandWindow(plan, makeSession: { _ in session })
        defer { app.close() }
        try await waitFor("the first reader") { session.terminal.string.contains("first-ready") }
        let job = try #require(session.process.foregroundJob())
        let insert = try #require(session.prepareSharedInsertion())
        let sends = session.process.sendCount
        // Advance without typing. The exec preserves the foreground group.
        try Data().write(to: home.appending(path: "advance"))
        try await waitFor("the new reader") { session.terminal.string.contains("input-ready") }
        try #require(session.process.foregroundJob() == job)
        #expect(!insert("stale"))
        #expect(session.process.sendCount == sends)
        let fresh = try #require(session.prepareSharedInsertion())
        try #require(fresh("fresh"))
        try app.type("x", in: session.terminal)
        let expected = Data("\u{1b}[200~fresh\u{1b}[201~x".utf8)
        try await verifyPastedBytes(expected, at: home.appending(path: "bytes"))
    }

    func sharedForegroundReader(_ reader: ShellLaunchPlan, replacing: Bool = false)
        -> ShellLaunchPlan
    {
        let replacement = #"""
            /bin/sh -c '
                printf "\033[?2004hfirst-ready\r\n"
                while [ ! -f advance ]; do /bin/sleep 0.02; done
                exec "$@"
            ' sh "$@"
            """#
        let command = replacing ? replacement : #""$@""#
        let script = "set -m || exit 2\n\(command)\nexit $?"
        return ShellLaunchPlan(
            executable: "/bin/bash",
            arguments: ["-c", script, "bash", reader.executable] + reader.arguments,
            argumentZero: "bash", directory: reader.directory)
    }
}
