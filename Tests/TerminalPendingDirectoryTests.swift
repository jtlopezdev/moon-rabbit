// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func onlyAConfirmedLiveChildCanSupplyTheCurrentDirectory() {
        var reads: [pid_t] = []
        func read(_ launch: LocalProcessLaunchDirectory?, _ pid: pid_t) -> ShellDirectorySample {
            ShellDirectorySample.read(launch: launch, pid: pid) {
                reads.append($0)
                return "/actual"
            }
        }
        let pending = read(.pending("/project"), 42)
        #expect(pending == ShellDirectorySample(launch: "/project", current: nil, hasChild: true))
        let ended = read(.ready("/home"), 0)
        #expect(ended == ShellDirectorySample(launch: "/home", current: nil, hasChild: false))
        #expect(read(.failed(ENOENT), 42).launch == nil)
        #expect(read(nil, 42).current == nil)
        #expect(reads.isEmpty)
        let running = read(.ready("/home"), 42)
        #expect(
            running == ShellDirectorySample(launch: "/home", current: "/actual", hasChild: true))
        #expect(reads == [42])
    }

    @Test
    func confirmedFallbackRefreshesThePickerOnceAndNeverReplacesALaterDirectory() {
        let session = CompositionSession(frame: .zero)
        let plan = ShellLaunchPlan.login(shell: nil, homeDirectory: "/private/tmp")
            .inheriting("/private/var")
        var changes = 0
        let pane = TerminalPane(session: session) { _, event in
            if case .contextChanged = event { changes += 1 }
        }
        pane.prepare(plan)
        session.launch(plan)
        #expect(pane.sampleShellDirectory() == "/private/var")
        session.launchDirectory = "/private/tmp"
        #expect(pane.sampleShellDirectory() == "/private/tmp")
        #expect(pane.sampleShellDirectory() == "/private/tmp")
        #expect(changes == 1)
        session.directory = "/private/var"
        #expect(pane.sampleShellDirectory() == "/private/var")
        #expect(changes == 2)
        session.directory = nil
        #expect(pane.captureWorkspaceDirectory() == "/private/var")
    }

    @Test(arguments: [false, true])
    func newShellInheritsThePlannedProjectWhileTheFirstDirectoryIsPending(split: Bool) throws {
        let sessions = CompositionSessions()
        let plan = ShellLaunchPlan.login(shell: nil, homeDirectory: "/private/tmp")
        let delegate = TerminalApplicationDelegate(
            launchPlan: plan, defaults: AppFixture.isolatedDefaults(),
            makeSession: sessions.make)
        let app = AppFixture(unlaunched: delegate)
        defer { app.close() }
        let project = URL(filePath: "/private/var")
        delegate.application(app.application, open: [project])
        app.finishLaunching()
        let controller = try #require(delegate.controllers.first)
        let window = try #require(controller.window)
        let original = try #require(sessions.created.first)
        try #require(original.isRunning && original.directory == nil)
        try #require(window.title == "var" && window.tab.toolTip == project.path)
        if split {
            try app.press("d", keyCode: 2, in: window)
        } else {
            try app.press("t", keyCode: 17, in: window)
        }
        try #require(sessions.created.count == 2)
        #expect(sessions.created[1].launchPlan?.directory == project.path)
        #expect(sessions.created[1].launchPlan?.fallbackDirectory == plan.directory)
        #expect(original.isRunning)
    }

    @Test
    func snapshotFollowsTheFirstConfirmedDirectoryAndLaterMovement() throws {
        let sessions = CompositionSessions()
        let app = AppFixture(
            .login(shell: nil, homeDirectory: "/private/var"), makeSession: sessions.make)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let original = try #require(sessions.created.first)
        let workspace = TerminalWorkspaceRestoration(defaults: AppFixture.isolatedDefaults())
        func saved() -> [String?]? {
            workspace.snapshot(in: app.application, controllers: [controller])?.groups.first?
                .directories
        }
        #expect(saved() == ["/private/var"])
        original.directory = "/private/tmp"
        #expect(saved() == ["/private/tmp"])
        original.directory = "/private/etc"
        #expect(saved() == ["/private/etc"])
        original.directory = nil
        #expect(saved() == ["/private/etc"])
        #expect(controller.directoryForNewShell() == nil)
    }
}
