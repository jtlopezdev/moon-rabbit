// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

@MainActor
struct CodexProject {
    let directory: URL
    let writes = AgentSmokeWrites()
    var root: URL { directory.deletingLastPathComponent() }
    var home: URL { root.appending(path: "home") }
    var events: [String] {
        get throws {
            let text = try String(contentsOf: root.appending(path: "events"), encoding: .utf8)
            return text.components(separatedBy: "\n").filter { !$0.isEmpty }
        }
    }

    func open(using board: NSPasteboard) -> AppFixture {
        let plan = ShellLaunchPlan.login(shell: "/bin/zsh", homeDirectory: home.path)
            .enablingHistory(.bundled(), zshDirectory: nil)
        let defaults = AppFixture.isolatedDefaults()
        let activity = TerminalCopyActivity(defaults: defaults, pasteboard: board)
        let delegate = TerminalApplicationDelegate(launchPlan: plan, defaults: defaults) { frame in
            let session = PrismSession(frame: frame, parentEnvironment: ["HOME": home.path])
            session.terminal.recordCopy(with: activity)
            writes.attach(to: session)
            return session
        }
        delegate.copyActivity = activity
        let app = AppFixture(unlaunched: delegate)
        delegate.application(app.application, open: [directory])
        app.finishLaunching()
        return app
    }

    func verifyLogin(_ pane: PrismTerminalView) async throws {
        try await waitFor("login shell in the Unicode project") { pane.shellPrompt == "shell[0]>" }
        let record = home.appending(path: "login-\(pane.smokeSession.process.shellPid)")
        let login = try String(contentsOf: record, encoding: .utf8)
        try #require(login == "\(directory.path)\n\(home.path)/bin/codex\nlogin-hook\n")
        try #require(pane.smokeSession.process.directorySample().current == directory.path)
    }
}

@MainActor
struct SiblingDraft {
    let pane: PrismTerminalView
    let recording: (screen: [String], capture: URL)?
    var waiting: String {
        recording == nil ? "Needs Input · Right pane" : "Needs Input · Left pane"
    }

    func check() throws {
        try #require(pane.smokeSession.process.running)
        if let recording {
            try #require(pane.projectRows == recording.screen)
            try #require(try Data(contentsOf: recording.capture) == Data("echo rabbit".utf8))
        } else {
            try #require(pane.string.contains(SharingRerun.partial))
            try #require(pane.string.contains("retry succeeded"))
        }
    }
}

extension PrismTerminalView {
    var projectRows: [String] { string.components(separatedBy: "\n") }

    var shellPrompt: String? {
        let row = projectRows.last { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let prompt = row?.trimmingCharacters(in: .whitespaces),
            prompt.hasPrefix("shell["), prompt.hasSuffix("]>")
        else { return nil }
        return prompt
    }

    func shows(_ text: String) -> Bool {
        projectRows.contains { $0.contains(text) }
    }

    var hasScrollbackMarker: Bool {
        String(decoding: smokeSession.scrollbackExportData(), as: UTF8.self).contains(
            "project-scrollback")
    }
}
