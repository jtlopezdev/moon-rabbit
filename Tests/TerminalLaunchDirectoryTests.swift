// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing
import UserNotifications

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func backgroundAgentNamesTheRestoredHomeBeforeTheFirstPoll() async throws {
        let folders = try LaunchFolders()
        defer { try? FileManager.default.removeItem(at: folders.root) }
        let question = #"printf '\033]7501;state=blocked\007'; IFS= read -r line"#
        let app = try launchAfterPlanning(
            folders, restoring: true, visible: false,
            then: "echo recorded; IFS= read -r line; " + question)
        defer { app.close() }
        let probe = NotificationProbe()
        probe.install(in: app)
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await expectHomeLaunch(in: controller, folders: folders, count: 1)
        controller.terminal.send(txt: "ask\n")
        try await waitFor("a background request for input") { !probe.posted.isEmpty }
        await drainTerminalCallbacks()
        #expect(probe.posted.map(\.content.title) == ["Needs Input"])
        #expect(probe.posted.map(\.content.body) == ["home"])
        #expect(window.tab.toolTip == folders.home.path)
        #expect(window.title == "home")
    }

    @Test(arguments: [false, true])
    func aVanishedExplicitFolderOrUnusableRestoreHomeFailsVisibly(restoring: Bool) async throws {
        let folders = try LaunchFolders()
        defer { try? FileManager.default.removeItem(at: folders.root) }
        if restoring { try FileManager.default.removeItem(at: folders.home) }
        let app = try launchAfterPlanning(folders, restoring: restoring, then: "exit 127")
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await waitFor("a launch failure or an unexpected shell exit") {
            window.title.hasPrefix("Moon Rabbit — Shell")
        }
        await drainTerminalCallbacks()
        #expect(!controller.terminal.process.running)
        #expect(!FileManager.default.fileExists(atPath: folders.record.path))
        #expect(window.title == "Moon Rabbit — Shell launch failed")
        #expect(window.tab.toolTip == window.title)
        #expect(agentSmokeTranscript(controller).localizedCaseInsensitiveContains("folder"))
    }

    @Test
    func aVanishedRestoredProjectStartsAtHomeAndTheSplitFollows() async throws {
        let folders = try LaunchFolders()
        defer { try? FileManager.default.removeItem(at: folders.root) }
        let app = try launchAfterPlanning(
            folders, restoring: true, then: "echo recorded; IFS= read -r line")
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await expectHomeLaunch(in: controller, folders: folders, count: 1)
        controller.refreshVisibleDirectoryTitle()
        #expect(window.title == folders.home.lastPathComponent)
        #expect(window.tab.toolTip == folders.home.path)
        #expect(try launchSnapshot(app).directories == [folders.home.path])

        let original = controller.terminal
        _ = try app.splitRight(in: controller)
        try await expectHomeLaunch(in: controller, folders: folders, count: 2)
        #expect(original.process.running)
        let snapshot = try launchSnapshot(app)
        #expect(snapshot.directories == [folders.home.path])
        #expect(snapshot.splits?[0]?.directory == folders.home.path)
    }

    @Test
    func restoredHomeSurvivesAnImmediateExit127BeforeTheFirstPoll() async throws {
        let folders = try LaunchFolders()
        defer { try? FileManager.default.removeItem(at: folders.root) }
        let app = try launchAfterPlanning(folders, restoring: true, then: "exit 127")
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await waitFor("the fast child's exit or a launch error") {
            window.title.hasPrefix("Moon Rabbit — Shell")
        }
        await drainTerminalCallbacks()
        #expect(window.title == "Moon Rabbit — Shell exited (status 127)")
        #expect(try folders.launches == folders.home.path + "\n")
        #expect(controller.activePane.localFolderLabel(homeDirectory: folders.home.path) == "~")
        #expect(try launchSnapshot(app).directories == [folders.home.path])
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
        let defaults = AppFixture.isolatedDefaults()
        if restoring {
            let group = TerminalWorkspaceSnapshot.Group(
                directories: [folders.project.path], selectedTab: 0)
            try seedWorkspace(.init(groups: [group]), in: defaults)
        }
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
