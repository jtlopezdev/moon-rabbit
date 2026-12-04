import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func appOpensNativeTabsWithIndependentInjectedSessions() throws {
        let plan = ShellLaunchPlan.login(shell: "/bin/sh", homeDirectory: "/private/tmp")
        let sessions = CompositionSessions()
        let app = AppFixture(plan, makeSession: sessions.make)
        defer { app.close() }
        #expect(sessions.created.count == 1)
        let first = try #require(sessions.created.first)
        let firstWindow = try #require(app.delegate.controllers.first?.window)
        #expect(first.view.window === firstWindow)
        #expect(first.launchPlan == plan)

        first.directory = "/private/var"
        try app.press("t", keyCode: 17, in: firstWindow)
        try #require(sessions.created.count == 2)
        let tab = try #require(sessions.created.last)
        let tabWindow = try #require(app.delegate.controllers.last?.window)
        #expect(tab.view.window === tabWindow)
        #expect(tab.launchPlan == plan.startingIn("/private/var"))
        #expect(firstWindow.tabGroup?.selectedWindow === tabWindow)

        tab.onEvent?(.titleChanged("Injected title"))
        #expect(tabWindow.title == "Injected title")
        tabWindow.close()
        #expect(tab.isClosed)
        #expect(first.isRunning)
    }

    @Test
    func startsWithThePlannedTitleAndKeepsItOnStatusChanges() throws {
        let session = CompositionSession(frame: .zero)
        session.directory = "/private/var"
        let controller = TerminalWindowController(session: session)
        let window = try #require(controller.window)
        defer { window.close() }
        controller.open(compositionLaunchPlan)
        #expect(window.title == "tmp")
        #expect(session.directoryReads == 0)

        session.onEvent?(.programStatusesChanged)
        #expect(window.title == "tmp")
        #expect(session.directoryReads == 0)
    }

    @Test
    func projectsThePaneIndicatorFromOneStatusSnapshot() {
        let session = CompositionSession(frame: .zero)
        session.launch(compositionLaunchPlan)
        session.latestProgramStatuses = [ProgramStatus(id: "", state: .done, isAcknowledged: false)]
        let pane = TerminalPane(session: session)
        #expect(pane.tabIndicator == .resultReady)
        #expect(session.programStatusReads == 1)
    }

    private var compositionLaunchPlan: ShellLaunchPlan {
        ShellLaunchPlan(
            executable: "/bin/sh", arguments: [], argumentZero: "sh", directory: "/private/tmp")
    }
}

@MainActor
private final class CompositionSessions {
    private(set) var created: [CompositionSession] = []

    func make(_ frame: NSRect) -> any TerminalSession {
        let session = CompositionSession(frame: frame)
        created.append(session)
        return session
    }
}

@MainActor
private final class CompositionSession: TerminalSession {
    let view: NSView
    private(set) var launchPlan: ShellLaunchPlan?
    private(set) var isClosed = false
    var latestProgramStatuses: [ProgramStatus] = []
    private(set) var programStatusReads = 0
    var onEvent: ((TerminalSessionEvent) -> Void)?
    var directory: String?
    private(set) var directoryReads = 0

    var programStatuses: [ProgramStatus] {
        programStatusReads += 1
        return latestProgramStatuses
    }

    var isRunning: Bool { launchPlan != nil && !isClosed }
    var canLaunch: Bool { !isRunning && !isClosed }

    init(frame: NSRect) {
        view = NSView(frame: frame)
    }

    func installAppearance(theme: TerminalTheme) {}
    func applyTheme(_ theme: TerminalTheme) {}
    func find(_ sender: NSMenuItem) {}
    func zoomText(_ zoom: TerminalTextZoom) {}
    func performHistoryAction(_ action: TerminalHistoryAction) {}

    func launch(_ plan: ShellLaunchPlan) {
        launchPlan = plan
    }

    func close() {
        isClosed = true
    }

    func shellDirectory() -> String? {
        directoryReads += 1
        return directory
    }

    func foregroundActivity() -> TerminalForeground {
        isRunning ? .shell : .inactive
    }
}
