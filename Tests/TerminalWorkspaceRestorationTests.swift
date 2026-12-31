import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func approvedQuitRestoresNativeTabOrderSelectionAndShellDirectories() async throws {
        let (suite, defaults) = privateDefaults()
        let expected = try await saveWorkspaceWithNativeTabs(defaults: defaults)
        let app = AppFixture(
            workspaceShell, defaults: AppFixture.isolatedDefaults(suiteName: suite)
        ).scoped()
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

        app.finishLaunching()
        #expect(app.delegate.controllers.count == 2)
        #expect(restored.windows.count == 2)
    }

    @Test(arguments: [
        (false, ["/private/tmp", "/private/etc"]),
        (true, ["/private/var", "/private/tmp"]),
    ])
    func missingWorkspaceDirectory(split: Bool, directories: [String]) async throws {
        let missing = "/private/tmp/\(UUID().uuidString)"
        let defaults = try savedWorkspace(
            split
                ? .split(.right, "/private/var", missing, secondary: true)
                : .tabs([missing, "/private/etc"], selected: 1))
        let (tab, window) = try AppFixture(workspaceShell, defaults: defaults).scoped()
            .firstWindow()
        if split {
            let panes = tab.paneViews.compactMap { $0 as? LocalProcessTerminalView }
            try await expectWorkspaceShells(panes, in: directories)
            #expect(window.firstResponder === panes[1])
        } else {
            let group = try #require(window.tabGroup)
            try await expectWorkspaceShells(in: group, directories: directories)
            #expect(group.selectedWindow?.tab.toolTip == "/private/etc")
        }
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
        try await expectOutput("started:\(directory)", in: tab.terminal.transcript)
    }

    @Test
    func quitSavesEveryWindowAndTracksTheFrontWindow() async throws {
        let defaults = AppFixture.isolatedDefaults()
        let (app, first, firstWindow) = try AppFixture(workspaceShell, defaults: defaults)
            .openWindow()
        let second = try app.open(.newWindow, in: firstWindow, expecting: 2)
        let secondWindow = try #require(second.window)
        try await changeWorkspaceDirectory(in: first.terminal, to: "/private/var")
        try await changeWorkspaceDirectory(in: second.terminal, to: "/private/etc")
        secondWindow.makeKeyAndOrderFront(nil)
        try #require(app.delegate.activeController === second)

        try quitWorkspace(app)
        let saved = try readQuitWorkspace(in: defaults)
        #expect(saved.version == 2)
        #expect(saved.groups.map(\.directories) == [["/private/var"], ["/private/etc"]])
        #expect(saved.frontGroup == 1)
    }

    @Test
    func unreadableWorkspaceOpensOneDefaultShell() async throws {
        let defaults = AppFixture.isolatedDefaults()
        defaults.set(Data([0xFF]), forKey: workspaceKey)
        let (app, controller) = try AppFixture(workspaceShell, defaults: defaults).openController()
        #expect(app.delegate.controllers.count == 1)
        try await expectOutput("started:/private/tmp", in: controller.terminal.transcript)
    }

    @Test(arguments: [true, false])
    func lastWindowWorkspace(cancelQuit: Bool) async throws {
        let defaults = try savedWorkspace(.tabs(["/private/var"]))
        let saved = try #require(defaults.data(forKey: workspaceKey))
        let (app, controller, window) = try AppFixture(workspaceShell, defaults: defaults)
            .openWindow()
        if cancelQuit {
            try await changeWorkspaceDirectory(in: controller.terminal, to: "/private/etc")
            try await controller.terminal.sendLine("block", until: controller.needsInput)
            var reply: Bool?
            #expect(app.delegate.requestTermination { reply = $0 } == .terminateLater)
            let sheet = try #require(window.attachedSheet)
            window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
            try await eventually(reply, equals: false)
            #expect(controller.terminal.process.running)
        } else {
            try await waitFor("the idle shell") {
                controller.terminal.transcript.contains("started:/private/var")
                    && !controller.requiresCloseConfirmation
            }
            window.performClose(nil)
            try await eventually(app.delegate.controllers.isEmpty, equals: true)
            #expect(app.delegate.applicationShouldTerminateAfterLastWindowClosed(app.application))
            try quitWorkspace(app)
        }
        #expect(defaults.data(forKey: workspaceKey) == (cancelQuit ? saved : nil))
    }

    private func saveWorkspaceWithNativeTabs(defaults: UserDefaults) async throws
        -> (order: [String], selected: String)
    {
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let (first, firstWindow) = try app.firstWindow()
        try await changeWorkspaceDirectory(in: first.terminal, to: "/private/var")
        try await app.editTabTitle("Review", window: firstWindow)
        let second = try app.open(.newTab, in: firstWindow)
        try #require(second !== first)
        try await changeWorkspaceDirectory(in: second.terminal, to: "/private/etc")
        try await eventually(second.window?.tab.title, equals: "Workspace /private/etc")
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

    func savedWorkspace(_ snapshot: TerminalWorkspaceSnapshot) throws -> UserDefaults {
        let defaults = AppFixture.isolatedDefaults()
        try seedWorkspace(snapshot, in: defaults)
        return defaults
    }

    func seedWorkspace(_ snapshot: TerminalWorkspaceSnapshot, in defaults: UserDefaults) throws {
        defaults.set(try JSONEncoder().encode(snapshot), forKey: workspaceKey)
    }

    func changeWorkspaceDirectory(in terminal: LocalProcessTerminalView, to path: String)
        async throws
    {
        terminal.send(txt: path + "\n")
        try await expectOutput("changed:\(path)", in: terminal.transcript)
    }

    private func expectWorkspaceShells(in group: NSWindowTabGroup, directories: [String])
        async throws
    {
        let tabs = group.windows.compactMap { $0.windowController as? TerminalWindowController }
        try await expectWorkspaceShells(tabs.map(\.terminal), in: directories)
    }

    func expectWorkspaceShells(_ panes: [LocalProcessTerminalView], in directories: [String])
        async throws
    {
        try #require(panes.count == directories.count)
        for (pane, directory) in zip(panes, directories) {
            try await expectOutput("started:\(directory)", in: pane.transcript)
        }
        let shells = panes.map { $0.process.shellPid }
        #expect(shells.allSatisfy { $0 > 0 } && Set(shells).count == directories.count)
    }
}

extension TerminalWorkspaceSnapshot {
    static func tabs(_ paths: [String], selected: Int = 0) -> Self {
        Self(groups: [.init(directories: paths, selectedTab: selected)])
    }

    static func split(
        _ direction: SplitDirection, _ first: String, _ second: String,
        secondary: Bool = false, fraction: Double? = nil
    ) -> Self {
        let split = Split(
            direction: direction, directory: second, selectsSecondary: secondary,
            dividerFraction: fraction)
        return Self(groups: [.init(directories: [first], selectedTab: 0, splits: [0: split])])
    }
}

let workspaceShell = shellFixture(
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
