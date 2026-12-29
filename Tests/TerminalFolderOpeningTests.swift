import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func startupConsumesQueuedFolderRequestsOnce() {
        let delegate = TerminalApplicationDelegate(
            launchPlan: folderOpeningShell, defaults: AppFixture.isolatedDefaults(),
            makeSession: startupSession)
        let first = URL(fileURLWithPath: "/first")
        let second = URL(fileURLWithPath: "/second")
        delegate.application(.shared, open: [first])
        delegate.application(.shared, open: [second, first])
        #expect(!delegate.isRunning)
        #expect(delegate.beginRunning() == [first, second, first])
        #expect(delegate.isRunning)
        #expect(delegate.beginRunning() == nil)
        #expect(delegate.controllers.isEmpty)
    }

    @Test
    func coldFolderRequestOpensOnlyItsDistinctDirectories() async throws {
        let fixture = try TerminalFolderFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let defaults = try folderDefaultsWithSavedWorkspace()
        let delegate = TerminalApplicationDelegate(
            launchPlan: folderOpeningShell, defaults: defaults,
            makeSession: { SwiftTermSession(frame: $0) })
        let app = AppFixture(unlaunched: delegate)
        defer { app.close() }
        sendFolderRequests([fixture.first], to: app)
        sendFolderRequests(Array(fixture.requests.dropFirst()), to: app)
        #expect(delegate.controllers.isEmpty)

        app.finishLaunching()
        let sessions = delegate.controllers
        try #require(sessions.count == 2)
        #expect(sessions.allSatisfy(isStandalone))
        #expect(sessions.allSatisfy { $0.paneViews.count == 1 })
        for (controller, directory) in zip(sessions, [fixture.first, fixture.second]) {
            try await expectFolderShell(controller, at: directory.path)
        }
    }

    @Test
    func invalidColdFolderRequestStillRestoresTheSavedWorkspace() async throws {
        let defaults = try folderDefaultsWithSavedWorkspace()
        let delegate = TerminalApplicationDelegate(
            launchPlan: folderOpeningShell, defaults: defaults,
            makeSession: { SwiftTermSession(frame: $0) })
        let app = AppFixture(unlaunched: delegate)
        defer { app.close() }
        let remote = try #require(URL(string: "file://example.com/private/var"))
        sendFolderRequests([remote], to: app)
        #expect(delegate.controllers.isEmpty)
        app.finishLaunching()

        let controller = try #require(delegate.controllers.first)
        #expect(delegate.controllers.count == 1)
        #expect(controller.paneViews.count == 2)
        try await expectFolderShell(controller, at: "/private/etc")
    }

    @Test
    func runningFolderRequestsSkipInvalidLocationsAndStopAtQuit() async throws {
        let fixture = try TerminalFolderFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let app = AppFixture(folderOpeningShell)
        defer { app.close() }
        let original = try #require(app.delegate.controllers.first)
        sendFolderRequests(
            [fixture.missing, fixture.missing.appendingPathComponent("..")], to: app)
        #expect(app.delegate.controllers.count == 1)

        sendFolderRequests(fixture.requests, to: app)
        try #require(app.delegate.controllers.count == 3)
        let opened = try #require(app.delegate.controllers.last)
        try await expectFolderShell(opened, at: fixture.second.path)
        #expect(app.delegate.controllers.first === original)
        #expect(app.delegate.controllers.dropFirst().allSatisfy(isStandalone))

        app.delegate.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification, object: app.application))
        sendFolderRequests([fixture.first], to: app)
        #expect(app.delegate.controllers.count == 3)
    }

    private func sendFolderRequests(_ urls: [URL], to app: AppFixture) {
        let recipient: any NSApplicationDelegate = app.delegate
        recipient.application?(app.application, open: urls)
    }

    private func isStandalone(_ controller: TerminalWindowController) -> Bool {
        guard let window = controller.window else { return false }
        return (window.tabGroup?.windows.count ?? 1) == 1
    }

    private var folderOpeningShell: ShellLaunchPlan {
        shellFixture(#"printf 'cwd:%s\n' "$PWD"; IFS= read -r line"#)
    }

    private func folderDefaultsWithSavedWorkspace() throws -> UserDefaults {
        let defaults = AppFixture.isolatedDefaults()
        let workspace = TerminalWorkspaceSnapshot(groups: [
            .init(
                directories: ["/private/etc"], selectedTab: 0,
                splits: [
                    0: .init(direction: .below, directory: "/private/var", selectsSecondary: false)
                ])
        ])
        try seedWorkspace(workspace, in: defaults)
        return defaults
    }

    private func expectFolderShell(_ controller: TerminalWindowController, at path: String)
        async throws
    {
        try await waitFor("the child to start in \(path)") {
            let text = String(decoding: controller.terminal.getBufferAsData(), as: UTF8.self)
            return controller.terminal.process.running
                && text.split(whereSeparator: \.isNewline)
                    .contains { $0.trimmingCharacters(in: .whitespaces) == "cwd:\(path)" }
        }
    }
}

private struct TerminalFolderFixture {
    let root: URL
    let first: URL
    let second: URL
    let file: URL
    let alias: URL
    let fifo: URL

    init() throws {
        root = URL(filePath: "/private/tmp/mr-" + UUID().uuidString, directoryHint: .isDirectory)
        first = root.appendingPathComponent("first folder 🐇", isDirectory: true)
        second = root.appendingPathComponent("second folder", isDirectory: true)
        file = second.appendingPathComponent("source file")
        alias = root.appendingPathComponent("alias")
        fifo = root.appendingPathComponent("named pipe")
        for directory in [first, second] {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
        }
        try Data().write(to: file)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: first)
        try #require(mkfifo(fifo.path, S_IRUSR | S_IWUSR) == 0)
    }

    var missing: URL { root.appendingPathComponent("missing") }
    var requests: [URL] { [first, file, missing, fifo, alias, first] }
}
