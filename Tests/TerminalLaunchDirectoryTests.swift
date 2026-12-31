// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SwiftTerm
import UserNotifications

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [true, false])
    func restoredHomeBeforeFirstPoll(background: Bool) async throws {
        let folders = try LaunchFolders()
        defer { try? FileManager.default.removeItem(at: folders.root) }
        let ready = "echo recorded; IFS= read -r line"
        let question = #"; printf '\033]7501;state=blocked\007'; IFS= read -r line"#
        let app = try launchAfterPlanning(
            folders, restoring: true, visible: !background,
            then: ready + (background ? question : ""))
        defer { app.close() }
        let probe = NotificationProbe()
        if background { probe.install(in: app) }
        let (controller, window) = try app.firstWindow()
        try await expectHomeLaunch(in: controller, folders: folders, count: 1)
        if background {
            try await controller.terminal.sendLine("ask", until: !probe.posted.isEmpty)
            await drainTerminalCallbacks()
            #expect(probe.posted.map(\.content.title) == ["Needs Input"])
            #expect(probe.posted.map(\.content.body) == ["home"])
        } else {
            controller.refreshVisibleDirectoryTitle()
        }
        #expect(window.title == "home" && window.tab.toolTip == folders.home.path)
        if !background {
            try await checkHomeSplit(in: app, controller: controller, folders: folders)
        }
    }

    private func checkHomeSplit(
        in app: AppFixture, controller: TerminalWindowController, folders: LaunchFolders
    ) async throws {
        #expect(try launchSnapshot(app).directories == [folders.home.path])
        let original = controller.terminal
        _ = try app.splitRight(in: controller)
        try await expectHomeLaunch(in: controller, folders: folders, count: 2)
        #expect(original.process.running)
        let snapshot = try launchSnapshot(app)
        #expect(snapshot.directories == [folders.home.path])
        #expect(snapshot.splits?[0]?.directory == folders.home.path)
    }

    @Test(arguments: [
        (false, true, "launch failed"), (true, false, "launch failed"),
        (true, true, "exited (status 127)"),
    ])
    func vanishedLaunchDirectory(restoring: Bool, home: Bool, expected: String) async throws {
        let folders = try LaunchFolders()
        defer { try? FileManager.default.removeItem(at: folders.root) }
        if !home { try FileManager.default.removeItem(at: folders.home) }
        let app = try launchAfterPlanning(folders, restoring: restoring, then: "exit 127")
        defer { app.close() }
        let (controller, window) = try app.firstWindow()
        try await eventually(window.title.hasPrefix("Moon Rabbit — Shell"))
        await drainTerminalCallbacks()
        #expect(window.title == "Moon Rabbit — Shell \(expected)")
        if restoring && home {
            #expect(try folders.launches == folders.home.path + "\n")
            #expect(controller.activePane.localFolderLabel(homeDirectory: folders.home.path) == "~")
            #expect(try launchSnapshot(app).directories == [folders.home.path])
        } else {
            #expect(!controller.terminal.process.running)
            #expect(!FileManager.default.fileExists(atPath: folders.record.path))
            #expect(window.tab.toolTip == window.title)
            #expect(agentSmokeTranscript(controller).localizedCaseInsensitiveContains("folder"))
        }
    }

    private func expectHomeLaunch(
        in controller: TerminalWindowController, folders: LaunchFolders, count: Int
    ) async throws {
        try await waitFor("the child to record its initial folder") {
            agentSmokeTranscript(controller).contains("recorded")
                || !controller.terminal.process.running
        }
        try #require(controller.terminal.process.running)
        #expect(try folders.launches == String(repeating: folders.home.path + "\n", count: count))
        #expect(controller.terminal.process.directorySample().current == folders.home.path)
    }

    private func launchSnapshot(_ app: AppFixture) throws -> TerminalWorkspaceSnapshot.Group {
        let workspace = TerminalWorkspaceRestoration(defaults: AppFixture.isolatedDefaults())
        let snapshot = workspace.snapshot(
            in: app.application, controllers: app.delegate.controllers)
        return try #require(snapshot?.groups.first)
    }

    private func launchAfterPlanning(
        _ folders: LaunchFolders, restoring: Bool, visible: Bool = true, then command: String
    )
        throws -> AppFixture
    {
        let defaults =
            try restoring
            ? savedWorkspace(.tabs([folders.project.path])) : AppFixture.isolatedDefaults()
        let script = #"pwd -P >> "$HOME/launches" || exit 1; "# + command
        let plan = shellFixture(script).startingIn(folders.home.path)
        let delegate = TerminalApplicationDelegate(
            launchPlan: plan, defaults: defaults,
            directoryTitlePolling: .init(wait: DirectoryPoll().wait, isUnoccluded: { _ in visible })
        ) { frame in
            // The app validated the URL or restored folder before requesting its session.
            folders.removeProjectIfPresent()
            return SwiftTermSession(frame: frame, parentEnvironment: ["HOME": folders.root.path])
        }
        let app = AppFixture(unlaunched: delegate)
        if !restoring { delegate.application(app.application, open: [folders.project]) }
        app.finishLaunching()
        return app
    }
}

private struct LaunchFolders {
    let root = URL(filePath: "/private/tmp/mr-" + UUID().uuidString, directoryHint: .isDirectory)
    var project: URL { root.appending(path: "project") }
    var home: URL { root.appending(path: "home") }
    var record: URL { root.appending(path: "launches") }
    var launches: String { get throws { try String(contentsOf: record, encoding: .utf8) } }

    init() throws {
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
    }

    func removeProjectIfPresent() {
        guard FileManager.default.fileExists(atPath: project.path) else { return }
        do {
            try FileManager.default.removeItem(at: project)
        } catch {
            Issue.record(error)
        }
    }
}

struct LoginAccountTests {
    @Test
    func buildsALoginPlanForTheCurrentAccount() {
        let plan = startupLaunchPlan()
        #expect(plan.directory == FileManager.default.homeDirectoryForCurrentUser.path)
        #expect(FileManager.default.isExecutableFile(atPath: plan.executable))
        #expect(plan.argumentZero == "-\(URL(filePath: plan.executable).lastPathComponent)")
    }

    @Test
    func acceptsAnExecutableLoginShell() {
        let plan = LoginAccount.launchPlan(shell: "/bin/sh", homeDirectory: "/home")
        #expect(plan.executable == "/bin/sh")
        #expect(plan.argumentZero == "-sh")
        #expect(plan.directory == "/home")
    }

    @Test
    func acceptsASymlinkToAnExecutableLoginShell() throws {
        let fileManager = FileManager.default
        let link = fileManager.temporaryDirectory.appending(path: "shell link=\(UUID())")
        try fileManager.createSymbolicLink(at: link, withDestinationURL: URL(filePath: "/bin/sh"))
        defer { try? fileManager.removeItem(at: link) }

        let plan = LoginAccount.launchPlan(shell: link.path, homeDirectory: "/home")
        #expect(plan.executable == link.path)
        #expect(plan.environment["SHELL"] == link.path)
        #expect(plan.argumentZero == "-\(link.lastPathComponent)")
    }

    @Test(
        arguments: [nil, "sh", "/bin", "/bin/sh/moon-rabbit-missing-shell", "/bin/sh\0suffix"]
            as [String?])
    func usesTheSystemShellWhenTheConfiguredPathIsUnavailable(shell: String?) {
        let plan = LoginAccount.launchPlan(shell: shell, homeDirectory: "/home")
        #expect(plan == ShellLaunchPlan.login(shell: nil, homeDirectory: "/home"))
    }

    @Test
    func rejectsANonExecutableFile() throws {
        let fileManager = FileManager.default
        let file = fileManager.temporaryDirectory.appending(path: UUID().uuidString)
        try Data().write(to: file, options: .withoutOverwriting)
        defer { try? fileManager.removeItem(at: file) }
        let plan = LoginAccount.launchPlan(shell: file.path, homeDirectory: "/home")
        #expect(plan.executable == "/bin/zsh")
    }
}
