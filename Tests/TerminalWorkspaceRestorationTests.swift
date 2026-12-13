import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func approvedQuitRestoresNativeTabOrderSelectionAndShellDirectories() async throws {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        let expected = try await saveWorkspaceWithNativeTabs(defaults: defaults)
        let app = AppFixture(
            workspaceShell, defaults: AppFixture.isolatedDefaults(suiteName: suite))
        defer { app.close() }
        let restored = try #require(app.delegate.controllers.first?.window?.tabGroup)
        try #require(restored.windows.count == 2)
        #expect(restored.selectedWindow?.tab.toolTip == expected.selected)
        #expect(restored.windows.map(\.tab.toolTip) == expected.order)
        try await expectWorkspaceShells(in: restored, directories: expected.order)
        #expect(restored.windows.map(\.tab.title) == ["etc", "Review"])
        #expect(restored.windows.map { $0.accessibilityTitle() } == ["etc", "Review"])
        try await app.selectOtherNativeTab(restored.windows[0])
        #expect(restored.selectedWindow?.accessibilityTitle() == "etc")
        try await app.selectOtherNativeTab(restored.windows[1])
        #expect(restored.selectedWindow?.accessibilityTitle() == "Review")

        app.delegate.applicationDidFinishLaunching(
            Notification(
                name: NSApplication.didFinishLaunchingNotification, object: app.application))
        #expect(app.delegate.controllers.count == 2)
        #expect(restored.windows.count == 2)
    }

    @Test
    func restoresOtherTabsWhenASavedDirectoryIsMissing() async throws {
        let defaults = AppFixture.isolatedDefaults()
        let deleted = "/private/tmp/\(UUID().uuidString)"
        try seedWorkspace([deleted, "/private/etc"], selectedTab: 1, in: defaults)
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let group = try #require(app.delegate.controllers.first?.window?.tabGroup)
        try await expectWorkspaceShells(in: group, directories: ["/private/tmp", "/private/etc"])
        #expect(group.selectedWindow?.tab.toolTip == "/private/etc")
    }

    @Test
    func quitKeepsAReportedDirectoryThatBecomesAvailableBeforeRelaunch() async throws {
        let directory = "/private/tmp/\(UUID().uuidString)"
        let defaults = AppFixture.isolatedDefaults()
        do {
            let sessions = CompositionSessions(directory: directory)
            let app = AppFixture(workspaceShell, defaults: defaults, makeSession: sessions.make)
            defer { app.close() }
            try quitWorkspace(app)
        }
        try FileManager.default.createDirectory(
            atPath: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(atPath: directory) }
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let tab = try #require(app.delegate.controllers.first)
        try await waitFor("the shell to use the now-available directory") {
            workspaceOutput(tab.terminal).contains("started:\(directory)")
        }
    }

    @Test
    func quitSavesEveryWindowAndTracksTheFrontWindow() async throws {
        let defaults = AppFixture.isolatedDefaults()
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let firstWindow = try #require(first.window)
        try app.press("n", keyCode: 45, in: firstWindow)
        try #require(app.delegate.controllers.count == 2)
        let second = try #require(app.delegate.controllers.last)
        let secondWindow = try #require(second.window)
        try await changeWorkspaceDirectory(in: first.terminal, to: "/private/var")
        try await changeWorkspaceDirectory(in: second.terminal, to: "/private/etc")
        secondWindow.makeKeyAndOrderFront(nil)
        try #require(app.delegate.activeController === second)

        try quitWorkspace(app)
        let data = try #require(defaults.data(forKey: workspaceKey))
        let saved = try JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: data)
        #expect(saved.version == 2)
        #expect(saved.groups.map(\.directories) == [["/private/var"], ["/private/etc"]])
        #expect(saved.frontGroup == 1)
    }

    @Test
    func unreadableWorkspaceOpensOneDefaultShell() async throws {
        let defaults = AppFixture.isolatedDefaults()
        defaults.set(Data([0xFF]), forKey: workspaceKey)
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        #expect(app.delegate.controllers.count == 1)
        try await waitFor("the default shell to launch") {
            workspaceOutput(controller.terminal).contains("started:/private/tmp")
        }
    }

    @Test
    func cancellingQuitLeavesTheSavedWorkspaceAndChildIntact() async throws {
        let defaults = AppFixture.isolatedDefaults()
        try seedWorkspace(["/private/var"], selectedTab: 0, in: defaults)
        let saved = try #require(defaults.data(forKey: workspaceKey))
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await changeWorkspaceDirectory(in: controller.terminal, to: "/private/etc")
        controller.terminal.send(txt: "block\n")
        try await waitFor("a shell that needs input") { controller.needsInput }

        var reply: Bool?
        #expect(app.delegate.requestTermination { reply = $0 } == .terminateLater)
        let sheet = try #require(window.attachedSheet)
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        try await waitFor("the canceled Quit decision") { reply == false }
        #expect(defaults.data(forKey: workspaceKey) == saved)
        #expect(controller.terminal.process.running)
    }

    @Test
    func closingTheLastWindowClearsTheWorkspaceOnExit() async throws {
        let defaults = AppFixture.isolatedDefaults()
        try seedWorkspace(["/private/var"], selectedTab: 0, in: defaults)
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await waitFor("the idle shell") {
            workspaceOutput(controller.terminal).contains("started:/private/var")
                && !controller.requiresCloseConfirmation
        }

        window.performClose(nil)
        try await waitFor("the last native window to close") { app.delegate.controllers.isEmpty }
        #expect(app.delegate.applicationShouldTerminateAfterLastWindowClosed(app.application))
        try quitWorkspace(app)
        #expect(defaults.data(forKey: workspaceKey) == nil)
    }

    private func saveWorkspaceWithNativeTabs(defaults: UserDefaults) async throws
        -> (order: [String], selected: String)
    {
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let firstWindow = try #require(first.window)
        try await changeWorkspaceDirectory(in: first.terminal, to: "/private/var")
        try await editTabTitle("Review", in: app, window: firstWindow)
        try app.press("t", keyCode: 17, in: firstWindow)
        let second = try #require(app.delegate.controllers.last)
        try #require(second !== first)
        try await changeWorkspaceDirectory(in: second.terminal, to: "/private/etc")
        try await waitFor("the second shell's title report") {
            second.window?.tab.title == "Workspace /private/etc"
        }
        let group = try await reorderWorkspaceTabs(first: firstWindow, second: second, in: app)
        try #require(group.windows.count == 2)
        #expect(group.windows.last?.tab.title == "Review")
        try quitWorkspace(app)
        return (["/private/etc", "/private/var"], "/private/var")
    }

    private func reorderWorkspaceTabs(
        first: NSWindow, second: TerminalWindowController, in app: AppFixture
    ) async throws -> NSWindowTabGroup {
        let group = try #require(first.tabGroup)
        let second = try #require(second.window)
        if group.windows.first !== second { group.insertWindow(second, at: 0) }
        try #require(group.windows.first === second)
        if group.selectedWindow !== first {
            let menu = try #require(app.application.windowsMenu)
            let item = try #require(menu.item(withTitle: "Show Next Tab"))
            let action = try #require(item.action)
            try #require(app.application.sendAction(action, to: second, from: item))
        }
        try await waitFor("the first-created tab to be selected") { group.selectedWindow === first }
        return group
    }

    private var workspaceKey: String { "terminalWorkspace" }

    private func seedWorkspace(
        _ directories: [String?], selectedTab: Int, in defaults: UserDefaults
    ) throws {
        try seedWorkspace(
            TerminalWorkspaceSnapshot(groups: [
                .init(directories: directories, selectedTab: selectedTab)
            ]),
            in: defaults)
    }

    func seedWorkspace(_ snapshot: TerminalWorkspaceSnapshot, in defaults: UserDefaults) throws {
        defaults.set(try JSONEncoder().encode(snapshot), forKey: workspaceKey)
    }

    func changeWorkspaceDirectory(in terminal: LocalProcessTerminalView, to path: String)
        async throws
    {
        terminal.send(txt: path + "\n")
        try await waitFor("shell to change directory to \(path)") {
            workspaceOutput(terminal).contains("changed:\(path)")
        }
    }

    private func expectWorkspaceShells(in group: NSWindowTabGroup, directories: [String])
        async throws
    {
        let tabs = group.windows.compactMap { $0.windowController as? TerminalWindowController }
        try #require(tabs.count == directories.count)
        for (tab, directory) in zip(tabs, directories) {
            try await waitFor("fresh shell to start in \(directory)") {
                workspaceOutput(tab.terminal).contains("started:\(directory)")
            }
        }
        let shells = tabs.map { $0.terminal.process.shellPid }
        #expect(shells.allSatisfy { $0 > 0 } && Set(shells).count == directories.count)
    }

    func workspaceOutput(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
    }

    var workspaceShell: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo || exit 1
            printf 'initial-grid:%s\n' "$(/bin/stty size)"
            printf 'started:%s\n' "$PWD"
            while IFS= read -r directory; do
                if [ "$directory" = block ]; then
                    printf '\033]7501;app=workspace-test:state=blocked\007'
                    continue
                fi
                if cd "$directory"; then
                    printf '\033]2;Workspace %s\007changed:%s\n' "$PWD" "$PWD"
                fi
            done
            """#)
    }
}
