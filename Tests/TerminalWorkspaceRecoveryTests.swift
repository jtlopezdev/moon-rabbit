import Foundation
import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    enum WorkspaceFormat: String {
        case damaged, otherType
        case future = #"{"version":3,"groups":[{"directories":["/private/var"]}]}"#
        case empty = #"{"version":2,"groups":[false]}"#
        case legacy = #"{"version":1,"directories":["/private/etc"],"selectedTab":0}"#
        case partial =
            #"{"version":2,"groups":[false,{"directories":["/private/etc"],"selectedTab":0}]}"#

        var original: NSObject {
            if self == .otherType { return "unknown-format" as NSString }
            return (self == .damaged ? Data([0xFF]) : Data(rawValue.utf8)) as NSData
        }
    }

    enum RecoveryAction { case preserve, openFolder, lateWrite, lastWindow, migrate }

    @Test(arguments: [
        (WorkspaceFormat.future, RecoveryAction.preserve), (.damaged, .preserve),
        (.empty, .preserve), (.otherType, .preserve), (.future, .openFolder),
        (.future, .lateWrite), (.future, .lastWindow), (.legacy, .migrate), (.partial, .migrate),
    ])
    func workspaceRecovery(format: WorkspaceFormat, action: RecoveryAction) async throws {
        let (suite, defaults) = privateDefaults()
        let key = "terminalWorkspace"
        if action != .lateWrite { defaults.set(format.original, forKey: key) }
        let app =
            action == .migrate
            ? AppFixture(workspaceShell, defaults: defaults)
            : launchForRecovery(defaults, openFolder: action == .openFolder)
        defer { app.close() }
        let folder = action == .openFolder || action == .migrate ? "/private/etc" : "/private/tmp"
        try await verifyRecoveryShell(in: app, folder: folder, close: action == .lastWindow)
        if action == .lateWrite { defaults.set(format.original, forKey: key) }
        try #require(format.original.isEqual(defaults.object(forKey: key)))
        try quitWorkspace(app)
        if action == .migrate {
            let saved = try readQuitWorkspace(in: defaults)
            #expect(saved.version == 2)
            #expect(saved.groups.map(\.directories) == [["/private/etc"]])
            #expect(defaults.data(forKey: key) != Data(format.rawValue.utf8))
        } else {
            let reopened = AppFixture.isolatedDefaults(suiteName: suite)
            #expect(format.original.isEqual(reopened.object(forKey: key)))
        }
    }

    private func verifyRecoveryShell(in app: AppFixture, folder: String, close: Bool) async throws {
        let controller = try #require(app.delegate.controllers.first)
        try await waitFor("the requested shell in \(folder)") {
            String(decoding: controller.activePane.session.scrollbackExportData(), as: UTF8.self)
                .contains("started:\(folder)") && !controller.requiresCloseConfirmation
        }
        try #require(app.delegate.controllers.count == 1)
        if close {
            try #require(controller.window).performClose(nil)
            try await eventually(app.delegate.controllers.isEmpty, equals: true)
        }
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

    @Test(arguments: [WorkspaceFormat.damaged, .future, .otherType])
    func recoveryTracksRenamesAndLastWindowClose(conflict: WorkspaceFormat) async throws {
        let (suite, defaults) = privateDefaults()
        defaults.set(conflict.original, forKey: "terminalWorkspace")
        let titles: [String?] = [nil, "First", "Second", nil, nil]
        for (title, rename) in zip(titles, titles.dropFirst()) {
            try await quitRecoveredWorkspace(suite, expecting: title, rename: rename)
        }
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

@MainActor
final class TerminalWorkspaceStoreTests {
    private let suite = UUID().uuidString
    private lazy var defaults = AppFixture.isolatedDefaults(suiteName: suite)

    isolated deinit { defaults.removePersistentDomain(forName: suite) }

    private lazy var store = TerminalWorkspaceStore(defaults: defaults)
    private let key = "terminalWorkspace"
    private let unreadable = Data([0xFF])
    private let layout = TerminalWorkspaceSnapshot(groups: [
        .init(directories: ["/project"], selectedTab: 0)
    ])

    @Test(arguments: [false, true])
    func encodingFailureKeepsTheLastGoodLayout(recovering: Bool) {
        if recovering { defaults.set(unreadable, forKey: key) }
        store.save(layout)
        let frame = CGRect(x: CGFloat.infinity, y: 0, width: 800, height: 600)
        let invalid = TerminalWorkspaceSnapshot(groups: [
            .init(directories: ["/other"], selectedTab: 0, frame: frame)
        ])
        #expect(throws: EncodingError.self) { try JSONEncoder().encode(invalid) }
        store.save(invalid)
        #expect(store.load()?.directoryCandidates == ["/project"])
    }

    @Test
    func damagedRecoveryCanBeReplacedWithoutChangingTheOriginal() {
        defaults.set(unreadable, forKey: key)
        defaults.set(
            ["original": unreadable, "layout": Data([0xFE])],
            forKey: "terminalWorkspace.recovery.v2")
        #expect(store.load() == nil)
        store.save(layout)
        #expect(store.load()?.directoryCandidates == ["/project"])
        #expect(defaults.data(forKey: key) == unreadable)
    }

    @Test
    func aDifferentUnreadableValueDoesNotRestoreStaleTabs() {
        defaults.set(unreadable, forKey: key)
        store.save(layout)
        #expect(store.load()?.directoryCandidates == ["/project"])
        defaults.set(Data([0xFE]), forKey: key)
        #expect(store.load() == nil)
    }

    @Test(arguments: [false, true])
    func normalSavesRetireRecoveryAfterRepairOrRemoval(repaired: Bool) {
        defaults.set(unreadable, forKey: key)
        store.save(layout)
        if repaired {
            defaults.set(Data(#"{"version":1,"directories":["/fixed"]}"#.utf8), forKey: key)
            #expect(store.load()?.directoryCandidates == ["/fixed"])
        } else {
            defaults.removeObject(forKey: key)
            #expect(store.load() == nil)
        }
        store.save(repaired ? layout : nil)
        defaults.set(unreadable, forKey: key)
        #expect(store.load() == nil)
    }
}

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func quitRestoresTheKnownDirectoryAfterItsShellExits(explicitTitleFirst: Bool) async throws {
        let defaults = AppFixture.isolatedDefaults()
        try await saveWorkspaceWithExitedShell(
            defaults: defaults, explicitTitleFirst: explicitTitleFirst)
        let (_, tab) = try AppFixture(workspaceShell, defaults: defaults).openController()
        try await expectOutput("started:/private/etc", in: tab.terminal.transcript)
    }

    private func saveWorkspaceWithExitedShell(
        defaults: UserDefaults, explicitTitleFirst: Bool
    ) async throws {
        let app = AppFixture(
            directoryReportingShell, defaults: defaults,
            directoryTitlePolling: .init(isUnoccluded: { _ in true }))
        defer { app.close() }
        let (tab, window) = try app.firstWindow()
        window.orderFrontRegardless()
        try await changeReportedDirectory(
            of: tab.terminal, in: window, explicitTitleFirst: explicitTitleFirst)

        try await tab.terminal.sendLine(
            "finish", until: window.title == "Moon Rabbit — Shell exited")
        try quitWorkspace(app)
        let snapshot = try readQuitWorkspace(in: defaults)
        try #require(snapshot.groups.map(\.directories) == [["/private/etc"]])
    }

    private func changeReportedDirectory(
        of terminal: LocalProcessTerminalView, in window: NSWindow, explicitTitleFirst: Bool
    ) async throws {
        let session = try #require(terminal.processDelegate as? SwiftTermSession)
        let recorder = TerminalEventRecorder(session)
        terminal.processDelegate = recorder
        defer { terminal.processDelegate = session }
        if explicitTitleFirst {
            try await terminal.sendLine("rename", until: window.title == "Build output")
        }

        try await terminal.sendLine("report", until: recorder.events.contains(.directory))
        if !explicitTitleFirst {
            #expect(window.tab.toolTip == "/private/etc")
            try await terminal.sendLine("rename", until: window.title == "Build output")
        }
        #expect(window.tab.toolTip == "/private/etc")
    }
}

private let directoryReportingShell = shellFixture(
    #"""
    while IFS= read -r command; do
        case "$command" in
            rename) printf '\033]0;Build output\007' ;;
            report) cd /private/etc || exit 1; printf '\033]7;file:///private/var\007' ;;
            finish) break ;;
        esac
    done
    """#)
