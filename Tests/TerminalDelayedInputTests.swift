// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

enum DelayedInputKind: String, CaseIterable {
    case paste, clipboard, promise, filePicker
}

enum ReaderTransition: CaseIterable {
    case unchanged, differentExecutable, sameExecutable
}

extension TerminalWindowTests {
    @Test(arguments: DelayedInputKind.allCases, ReaderTransition.allCases)
    func delayedInputRequiresTheOriginalRecipient(
        _ kind: DelayedInputKind, replacing: ReaderTransition
    )
        async throws
    {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        try #require(board.setString("secret", forType: .string))
        let plan = delayedInputShell(in: home, kind: kind, replacing: replacing)
        let app = delayedInputApp(plan, in: home, board: board)
        defer { app.close() }
        let reader = try DelayedInputReader(app: app, home: home)
        let target = try await reader.waitForShell("original-ready")
        let payload = try await reader.begin(kind)

        try Data().write(to: home.appending(path: "advance"))
        try await reader.requireSameJob(target)
        try await reader.finish(payload, stale: replacing != .unchanged)
    }

    @Test
    func returnDoesNotForwardAPromiseToTheNextCommand() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        try "PS1='input-ready> '".write(
            to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        let plan = ShellLaunchPlan.login(shell: "/bin/zsh", homeDirectory: home.path)
            .enablingHistory(.bundled(), zshDirectory: nil)
        let app = delayedInputApp(plan, in: home, board: board)
        defer { app.close() }
        let reader = try DelayedInputReader(app: app, home: home)
        let target = try await reader.waitForShell("input-ready>")
        reader.terminal.send(txt: "source ./reader")
        try await reader.waitForOutput("source ./reader")
        let payload = try await reader.begin(.promise)

        try app.type("\r", keyCode: 36, in: reader.terminal)
        try await reader.requireSameJob(target)
        try await reader.finish(payload, stale: true)
    }

    private func delayedInputApp(_ plan: ShellLaunchPlan, in home: URL, board: NSPasteboard)
        -> AppFixture
    {
        AppFixture(plan) {
            SwiftTermSession(
                frame: $0, parentEnvironment: ["HOME": home.path],
                clipboardPasteboard: board, isClipboardTarget: { _ in true })
        }
    }

    private func delayedInputShell(
        in home: URL, kind: DelayedInputKind, replacing: ReaderTransition
    )
        -> ShellLaunchPlan
    {
        let script = #"""
            /bin/stty raw -echo || exit 1
            printf 'original-ready\n'
            if [ "$1" = clipboard ]; then printf '\033]52;p;?\033\\'; fi
            while [ ! -f advance ]; do /bin/sleep 0.02; done
            \#(replacing == .unchanged ? "source ./reader" : "exec /bin/zsh -f ./reader")
            """#
        let shell = replacing == .differentExecutable ? "/bin/sh" : "/bin/zsh"
        return ShellLaunchPlan(
            executable: shell, arguments: ["-c", script, "fixture", kind.rawValue],
            argumentZero: shell, directory: home.path)
    }
}

@MainActor
private struct DelayedInputReader {
    let app: AppFixture
    let controller: TerminalWindowController
    let terminal: SystemAppearanceTerminalView
    let window: NSWindow
    let bytes: URL
    let promise = DeferredScreenshotPromiseFixture()
    let picker = FileChoiceFixture()

    init(app: AppFixture, home: URL) throws {
        let controller = try #require(app.delegate.controllers.first)
        self.app = app
        self.controller = controller
        terminal = try #require(controller.terminal as? SystemAppearanceTerminalView)
        window = try #require(controller.window)
        bytes = home.appending(path: "bytes")
        let script = #"""
            exec 3>bytes
            printf 'reader-ready:%d\r\n' "$$"
            while IFS= read -r -k 1 byte; do printf '%s' "$byte" >&3; done
            """#
        try script.write(to: home.appending(path: "reader"), atomically: true, encoding: .utf8)
    }

    func waitForOutput(_ text: String) async throws {
        try await waitFor(text) { agentSmokeTranscript(controller).contains(text) }
    }

    func waitForShell(_ marker: String) async throws -> TerminalForegroundJob {
        try await waitForOutput(marker)
        let job = try #require(terminal.process.foregroundJob())
        try #require(job.isShell)
        return job
    }

    func requireSameJob(_ target: TerminalForegroundJob) async throws {
        let reader = try await waitForShell("reader-ready:\(target.shellPID)")
        try #require(reader == target)
    }

    func begin(_ kind: DelayedInputKind) async throws -> Data {
        if kind == .filePicker {
            app.delegate.chooseFilePaths = picker.choose
            try app.insertFilePaths()
            try #require(picker.window === window && picker.reply != nil)
            return Data("'/tmp/secret'".utf8)
        }
        if kind == .promise {
            try #require(terminal.receivePromisedFiles([promise]))
            let file = try #require(promise.destination).appending(path: "Screenshot.png")
            let path = try #require(TerminalFileDrop.pasteText(for: [file.path]))
            return Data((path + " ").utf8)
        }
        if kind == .paste { terminal.pasteText("pending\n") }
        try await waitFor("the approval sheet") { window.attachedSheet != nil }
        let payload = kind == .paste ? "pending\r" : "\u{1b}]52;p;c2VjcmV0\u{1b}\\"
        return Data(payload.utf8)
    }

    private func resolve() async throws {
        if let reply = picker.reply {
            reply([URL(filePath: "/tmp/secret")])
        } else if promise.destination != nil {
            try promise.finishWriting()
        } else {
            let sheet = try #require(window.attachedSheet)
            window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
            try await waitFor("the approval sheet to close") { window.attachedSheet == nil }
        }
        await drainTerminalCallbacks()
    }

    func finish(_ payload: Data, stale: Bool) async throws {
        let initial = try Data(contentsOf: bytes)
        try #require(initial.isEmpty)
        let sends = terminal.process.sendCount
        try await resolve()
        if stale { try await expectDiscarded(sends: sends) }
        // Let the reader finish recording any unexpected write before sending fresh keys.
        if !stale || terminal.process.sendCount != sends {
            try await waitForBytes(payload.count)
        }
        let expected = stale ? Data() : payload
        let beforeFreshKeys = try Data(contentsOf: bytes)
        #expect(beforeFreshKeys == expected)
        try #require(window.makeFirstResponder(terminal))
        let before = terminal.process.sendCount
        try app.type("x", keyCode: 7, in: terminal)
        try app.type("x", keyCode: 7, in: terminal)
        try await waitForBytes(beforeFreshKeys.count + 2)
        await drainTerminalCallbacks()
        let final = try Data(contentsOf: bytes)
        #expect(terminal.process.sendCount == before + 2)
        #expect(final == expected + Data("xx".utf8))
    }

    private func expectDiscarded(sends: Int) async throws {
        if let folder = promise.destination {
            try await waitFor("the pending file to be discarded or sent") {
                !FileManager.default.fileExists(atPath: folder.path)
                    || terminal.process.sendCount != sends
            }
            #expect(!FileManager.default.fileExists(atPath: folder.path))
        }
        // SwiftTerm records each send synchronously, before the asynchronous PTY write.
        #expect(terminal.process.sendCount == sends)
    }

    private func waitForBytes(_ count: Int) async throws {
        try await waitFor("the reader to record \(count) bytes") {
            guard let data = try? Data(contentsOf: bytes) else { return false }
            return data.count >= count
        }
    }
}
