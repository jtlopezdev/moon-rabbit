import SwiftTerm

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

    enum FolderRequest: CaseIterable { case queued, remote, running }

    @Test(arguments: FolderRequest.allCases)
    func openingFolders(request: FolderRequest) async throws {
        let fixture = TerminalFolderFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        if request != .remote { try fixture.prepare() }
        let running = request == .running
        let app = try running ? AppFixture(folderOpeningShell) : queuedFolders(fixture, request)
        defer { app.close() }
        let original = try #require(app.delegate.controllers.first)
        if running {
            let missing = fixture.missing
            sendFolderRequests([missing, missing.appendingPathComponent("..")], to: app)
            #expect(app.delegate.controllers.count == 1)
            sendFolderRequests(fixture.requests, to: app)
        }
        let sessions = app.delegate.controllers.dropFirst(running ? 1 : 0)
        let folders =
            request == .remote ? ["/private/etc"] : [fixture.first.path, fixture.second.path]
        try #require(sessions.count == folders.count)
        if request == .queued { #expect(sessions.allSatisfy(isStandalone)) }
        let panes = request == .remote ? 2 : 1
        #expect(sessions.allSatisfy { $0.paneViews.count == panes })
        for (controller, path) in zip(sessions, folders) {
            try await expectFolderShell(controller, at: path)
        }
        #expect(app.delegate.controllers.first === original)
        if running { verifyFolderRequestsStopAtQuit(fixture.first, in: app) }
    }

    private func queuedFolders(_ fixture: TerminalFolderFixture, _ request: FolderRequest)
        throws -> AppFixture
    {
        let remote = try #require(URL(string: "file://example.com/private/var"))
        let defaults = try savedWorkspace(.split(.below, "/private/etc", "/private/var"))
        let delegate = TerminalApplicationDelegate(
            launchPlan: folderOpeningShell, defaults: defaults,
            makeSession: { SwiftTermSession(frame: $0) })
        let app = AppFixture(unlaunched: delegate)
        if request == .remote {
            sendFolderRequests([remote], to: app)
        } else {
            sendFolderRequests([fixture.first], to: app)
            sendFolderRequests(Array(fixture.requests.dropFirst()), to: app)
        }
        #expect(delegate.controllers.isEmpty)
        app.finishLaunching()
        return app
    }

    private func verifyFolderRequestsStopAtQuit(_ folder: URL, in app: AppFixture) {
        #expect(app.delegate.controllers.dropFirst().allSatisfy(isStandalone))
        app.delegate.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification, object: app.application))
        sendFolderRequests([folder], to: app)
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

    private func expectFolderShell(_ controller: TerminalWindowController, at path: String)
        async throws
    {
        try await waitFor("the child to start in \(path)") {
            let text = controller.terminal.transcript
            return controller.terminal.process.running
                && text.split(whereSeparator: \.isNewline)
                    .contains { $0.trimmingCharacters(in: .whitespaces) == "cwd:\(path)" }
        }
    }
}

private struct TerminalFolderFixture {
    let root = URL(filePath: "/private/tmp/mr-" + UUID().uuidString, directoryHint: .isDirectory)
    var first: URL { root.appendingPathComponent("first folder 🐇", isDirectory: true) }
    var second: URL { root.appendingPathComponent("second folder", isDirectory: true) }
    var file: URL { second.appendingPathComponent("source file") }
    var alias: URL { root.appendingPathComponent("alias", isDirectory: false) }
    var fifo: URL { root.appendingPathComponent("named pipe") }

    func prepare() throws {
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

private let folderOpeningShell = shellFixture(#"printf 'cwd:%s\n' "$PWD"; IFS= read -r line"#)
