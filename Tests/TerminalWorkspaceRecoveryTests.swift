import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    enum WorkspaceConflict: CaseIterable {
        case future, damaged, noUsableGroups, otherType, openFolder, lateWrite, lastWindow

        var original: NSObject {
            switch self {
            case .damaged: return Data([0xFF]) as NSData
            case .noUsableGroups: return Data(#"{"version":2,"groups":[false]}"#.utf8) as NSData
            case .otherType: return "unknown-format" as NSString
            default:
                return Data(#"{"version":3,"groups":[{"directories":["/private/var"]}]}"#.utf8)
                    as NSData
            }
        }
    }

    @Test(arguments: WorkspaceConflict.allCases)
    func quitPreservesUnreadableWorkspace(conflict: WorkspaceConflict) async throws {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = "terminalWorkspace"
        if conflict != .lateWrite { defaults.set(conflict.original, forKey: key) }
        let app = launchForRecovery(defaults, openFolder: conflict == .openFolder)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let directory = conflict == .openFolder ? "/private/etc" : "/private/tmp"
        try await waitFor("the requested shell directory") {
            String(decoding: controller.activePane.session.scrollbackExportData(), as: UTF8.self)
                .contains("started:\(directory)")
                && !controller.requiresCloseConfirmation
        }
        try #require(app.delegate.controllers.count == 1)
        if conflict == .lateWrite { defaults.set(conflict.original, forKey: key) }
        if conflict == .lastWindow {
            try #require(controller.window).performClose(nil)
            try await waitFor("the last window to close") { app.delegate.controllers.isEmpty }
        }
        try #require(conflict.original.isEqual(defaults.object(forKey: key)))
        try quitWorkspace(app)
        let reopened = AppFixture.isolatedDefaults(suiteName: suite)
        #expect(conflict.original.isEqual(reopened.object(forKey: key)))
    }

    private func launchForRecovery(_ defaults: UserDefaults, openFolder: Bool) -> AppFixture {
        let delegate = TerminalApplicationDelegate(
            launchPlan: workspaceShell, defaults: defaults, makeSession: startupSession)
        let app = AppFixture(unlaunched: delegate)
        if openFolder {
            delegate.application(app.application, open: [URL(fileURLWithPath: "/private/etc")])
        }
        app.finishLaunching()
        return app
    }

    @Test(arguments: [
        #"{"version":1,"directories":["/private/etc"],"selectedTab":0}"#,
        #"{"version":2,"groups":[false,{"directories":["/private/etc"],"selectedTab":0}]}"#,
    ])
    func quitUpdatesSalvageableWorkspace(json: String) async throws {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let initial = Data(json.utf8)
        defaults.set(initial, forKey: "terminalWorkspace")
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        try await waitFor("the shell in the restored group") {
            String(decoding: controller.activePane.session.scrollbackExportData(), as: UTF8.self)
                .contains("started:/private/etc")
                && !controller.requiresCloseConfirmation
        }
        try #require(app.delegate.controllers.count == 1)
        try quitWorkspace(app)
        let saved = try readQuitWorkspace(in: defaults)
        #expect(saved.version == 2)
        #expect(saved.groups.map(\.directories) == [["/private/etc"]])
        #expect(defaults.data(forKey: "terminalWorkspace") != initial)
    }

    @Test(arguments: [WorkspaceConflict.damaged, .future, .otherType])
    func recoveryTracksRenamesAndLastWindowClose(conflict: WorkspaceConflict) async throws {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(conflict.original, forKey: "terminalWorkspace")
        try await quitRecoveredWorkspace(suite, expecting: nil, rename: "First")
        try await quitRecoveredWorkspace(suite, expecting: "First", rename: "Second")
        try await quitRecoveredWorkspace(suite, expecting: "Second", rename: nil)
        try await quitRecoveredWorkspace(suite, expecting: nil, rename: nil)
        #expect(conflict.original.isEqual(defaults.object(forKey: "terminalWorkspace")))
    }

    private func quitRecoveredWorkspace(
        _ suite: String, expecting title: String?, rename: String?
    ) async throws {
        let sessions = CompositionSessions()
        let app = AppFixture(
            workspaceShell, defaults: AppFixture.isolatedDefaults(suiteName: suite),
            makeSession: sessions.make)
        defer { app.close() }
        let tab = try #require(app.delegate.controllers.first?.terminalWindow)
        #expect(tab.customTabTitle == title)
        if let rename {
            tab.setCustomTabTitle(rename)
            try #require(tab.customTabTitle == rename)
        } else {
            tab.performClose(nil)
            try await waitFor("the recovered window to close") { app.delegate.controllers.isEmpty }
        }
        try quitWorkspace(app)
    }
}
