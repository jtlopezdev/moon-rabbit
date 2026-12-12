// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

enum LiveCloseAction: CaseIterable {
    case pane, tab, quit

    var prompt: String {
        switch self {
        case .pane: "Close this pane?"
        case .tab: "Close this terminal?"
        case .quit: "Quit Moon Rabbit?"
        }
    }
}

extension TerminalWindowTests {
    @Test(arguments: LiveCloseAction.allCases, [false, true])
    func closingAReplacedLoginShellRequiresConsent(
        _ action: LiveCloseAction, reportsWorking: Bool
    ) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = try liveCloseApp(in: home, reportsWorking: reportsWorking)
        defer { app.close() }
        let target = try LiveCloseTarget(app: app, action: action, home: home)
        try await target.replaceLoginShell(reportsWorking: reportsWorking)
        try await target.decide(approve: false)
        try await target.verifyContinuedInput()
        try await target.decide(approve: true)
        try await target.verifyShutdown()
    }

    private func liveCloseApp(in home: URL, reportsWorking: Bool) throws -> AppFixture {
        try "PS1='login-ready> '".write(
            to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        let report = reportsWorking ? #"printf '\033]7501;state=working:app=codex\007'"# : ""
        let reader = #"""
            cd "$HOME" || exit 1
            /bin/stty raw -echo || exit 1
            exec 3>bytes
            trap 'printf T >>closed; exit 0' TERM
            \#(report)
            printf 'reader-ready:%d\r\n' "$$"
            while IFS= read -r -d '' -n 1 byte; do printf '%s' "$byte" >&3; done
            """#
        try reader.write(to: home.appending(path: "reader"), atomically: true, encoding: .utf8)
        let plan = ShellLaunchPlan.login(shell: "/bin/zsh", homeDirectory: home.path)
            .enablingHistory(.bundled(), zshDirectory: nil)
        return AppFixture(plan) {
            SwiftTermSession(frame: $0, parentEnvironment: ["HOME": home.path])
        }
    }
}

@MainActor
private struct LiveCloseTarget {
    let app: AppFixture
    let action: LiveCloseAction
    let window: NSWindow
    let terminal: LocalProcessTerminalView
    let session: any TerminalSession
    let original: LocalProcessTerminalView
    let bytes: URL
    let closed: URL

    init(app: AppFixture, action: LiveCloseAction, home: URL) throws {
        self.app = app
        self.action = action
        bytes = home.appending(path: "bytes")
        closed = home.appending(path: "closed")
        let first = try #require(app.delegate.controllers.first)
        original = first.terminal
        if action == .tab {
            try app.press("t", keyCode: 17, in: try #require(first.window))
            try #require(first.window?.tabGroup?.windows.count == 2)
        }
        let controller = try #require(app.delegate.controllers.last)
        window = try #require(controller.window)
        terminal = action == .pane ? try app.splitRight(in: controller) : controller.terminal
        session = controller.activePane.session
    }

    func replaceLoginShell(reportsWorking: Bool) async throws {
        try await waitFor("the login shell prompt") { transcript.contains("login-ready>") }
        let job = try #require(terminal.process.foregroundJob())
        try #require(job.isShell)
        terminal.send(txt: #"exec /bin/bash --noprofile --norc "$HOME/reader""# + "\n")
        try await waitFor("a live reader with the original PID") {
            transcript.contains("reader-ready:\(job.shellPID)")
        }
        try #require(terminal.process.foregroundJob() == job)
        try #require((terminal.sessionStatuses.first?.state == .working) == reportsWorking)
    }

    private var transcript: String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
    }

    func decide(approve: Bool) async throws {
        let sends = terminal.process.sendCount
        var replies: [Bool] = []
        if action == .quit {
            let decision = app.delegate.requestTermination { replies.append($0) }
            try #require(decision == .terminateLater)
        } else {
            try app.press("w", keyCode: 13, in: window)
        }
        let content = try #require(window.attachedSheet?.contentView)
        try #require(textValues(in: content).contains(action.prompt))
        try #require(!session.isClosed && session.isRunning && replies.isEmpty)
        let destructive = action == .quit ? "Quit" : "Close"
        try #require(alertButton(approve ? destructive : "Cancel", in: content)).performClick(nil)
        try await waitFor("the confirmation to resolve") {
            window.attachedSheet == nil && (action != .quit || !replies.isEmpty)
        }
        await drainTerminalCallbacks()
        #expect(replies == (action == .quit ? [approve] : []))
        #expect(terminal.process.sendCount == sends)
    }

    func verifyContinuedInput() async throws {
        try #require(!session.isClosed && session.isRunning)
        try #require(!FileManager.default.fileExists(atPath: closed.path))
        let before = try Data(contentsOf: bytes)
        try #require(before.isEmpty)
        try app.type("x", keyCode: 7, in: terminal)
        try app.type("x", keyCode: 7, in: terminal)
        try await waitFor("two fresh keys to reach the reader") {
            ((try? Data(contentsOf: bytes).count) ?? 0) >= 2
        }
        await drainTerminalCallbacks()
        #expect(try Data(contentsOf: bytes) == Data("xx".utf8))
    }

    func verifyShutdown() async throws {
        try await waitFor("the approved reader to exit") { !session.isRunning }
        await drainTerminalCallbacks()
        #expect(session.isClosed)
        #expect(try Data(contentsOf: closed) == Data("T".utf8))
        #expect(try Data(contentsOf: bytes) == Data("xx".utf8))
        if action != .quit {
            let survivor = try #require(app.delegate.controllers.first)
            #expect(app.delegate.controllers.count == 1)
            #expect(survivor.terminalPanes.count == 1)
            #expect(survivor.terminal === original && original.process.running)
        }
    }
}
