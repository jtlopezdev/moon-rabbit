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
        #expect(tab.launchPlan == plan.inheriting("/private/var"))
        #expect(firstWindow.tabGroup?.selectedWindow === tabWindow)

        tab.onEvent?(.titleChanged("Injected title"))
        #expect(tabWindow.title == "Injected title")
        tabWindow.close()
        #expect(tab.isClosed)
        #expect(first.isRunning)
    }

    @Test
    func directoryClockStartsAfterLaunchAndRestartsAfterLastClose() async throws {
        let sessions = CompositionSessions(directory: "/private/var")
        let poll = DirectoryPoll()
        let app = AppFixture(
            compositionLaunchPlan,
            directoryTitlePolling: TerminalDirectoryTitlePolling(
                wait: poll.wait, isUnoccluded: { _ in true }),
            makeSession: sessions.make)
        defer { app.close() }
        let window = try #require(app.delegate.controllers.first?.window)
        #expect(window.title == "tmp")
        try await waitFor("the first directory poll") { poll.waits == 1 }

        try await poll.advance()
        #expect(window.title == "var")
        window.performClose(nil)
        try await waitFor("the clock to stop after the last window closes") {
            poll.cancellations == 1 && poll.pending == 0
        }
        #expect(app.delegate.controllers.isEmpty)
        #expect(poll.waits == 2)

        app.delegate.newWindow(nil)
        let reopened = try #require(app.delegate.controllers.first?.window)
        #expect(reopened.title == "tmp")
        try await waitFor("the reopened window to start the clock") { poll.waits == 3 }
        try await poll.advance()
        #expect(reopened.title == "var")
    }

    @Test
    func directoryTickSkipsHiddenAndOccludedWindowsAndRevealRefreshesImmediately() async throws {
        let session = CompositionSession(frame: .zero)
        let occlusion = DirectoryOcclusion()
        let poll = DirectoryPoll()
        let app = AppFixture(
            compositionLaunchPlan,
            directoryTitlePolling: TerminalDirectoryTitlePolling(
                wait: poll.wait, isUnoccluded: { _ in occlusion.isUnoccluded }),
            makeSession: { _ in session })
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await waitFor("the first directory poll") { poll.waits == 1 }

        window.orderOut(nil)
        try #require(!window.isVisible)
        let hiddenReads = session.directoryReads
        session.directory = "/private/var"
        try await poll.advance()
        #expect(session.directoryReads == hiddenReads)
        #expect(window.title == "tmp")

        window.makeKeyAndOrderFront(nil)
        try await waitFor("a directory title update when the window is revealed") {
            window.title == "var"
        }
        try await expectOccludedDirectoryIsSkipped(
            in: window, controller: controller, session: session, occlusion: occlusion, poll: poll)
    }

    private func expectOccludedDirectoryIsSkipped(
        in window: NSWindow, controller: TerminalWindowController, session: CompositionSession,
        occlusion: DirectoryOcclusion, poll: DirectoryPoll
    ) async throws {
        #expect(poll.waits == 2)
        let reads = session.directoryReads
        session.directory = "/private/etc"
        occlusion.isUnoccluded = false
        let notification = Notification(
            name: NSWindow.didChangeOcclusionStateNotification, object: window)
        controller.windowDidChangeOcclusionState(notification)
        try await poll.advance()
        #expect(session.directoryReads == reads)
        #expect(window.title == "var")

        occlusion.isUnoccluded = true
        controller.windowDidChangeOcclusionState(notification)
        #expect(window.title == "etc")
        #expect(window.tab.toolTip == "/private/etc")
    }

    @Test
    func projectsThePaneIndicatorFromOneAttentionSnapshot() {
        let session = CompositionSession(frame: .zero)
        session.launch(compositionLaunchPlan)
        session.latestProgramStatuses = [ProgramStatus(id: "", state: .done, isAcknowledged: false)]
        let pane = TerminalPane(session: session)
        #expect(pane.tabIndicator == .resultReady)
        #expect(session.attentionSnapshotReads == 1)

        session.latestProgramStatuses.append(
            ProgramStatus(id: "worker", state: .blocked, isAcknowledged: false))
        #expect(pane.tabIndicator == .needsInput)
        #expect(session.attentionSnapshotReads == 2)

        session.exit(0)
        #expect(pane.tabIndicator == .resultReady)
        #expect(!pane.needsInput)
    }

    private var compositionLaunchPlan: ShellLaunchPlan {
        ShellLaunchPlan(
            executable: "/bin/sh", arguments: [], argumentZero: "sh", directory: "/private/tmp")
    }
}

@MainActor
final class CompositionSessions {
    private(set) var created: [CompositionSession] = []
    private let directory: String?

    init(directory: String? = nil) {
        self.directory = directory
    }

    func make(_ frame: NSRect) -> any TerminalSession {
        let session = CompositionSession(frame: frame)
        session.directory = directory
        created.append(session)
        return session
    }
}

@MainActor
final class CompositionSession: TerminalSession {
    private var episodes = AttentionEpisodes()
    let view: NSView
    let minimumViewportSize = CGSize.zero
    private(set) var launchPlan: ShellLaunchPlan?
    private var didExit = false
    private(set) var isClosed = false
    private(set) var closeCalls = 0
    var optionAsMetaKey = true
    var isActivePane: (@MainActor () -> Bool)?
    var hasScrollableHistory = false
    var hasTextSelection = false
    var latestProgramStatuses: [ProgramStatus] = [] {
        didSet { episodes = episodes.observing(latestProgramStatuses) }
    }
    private(set) var attentionSnapshotReads = 0
    private(set) var directoryReads = 0
    var onEvent: ((TerminalSessionEvent) -> Void)?
    var onNotification: ((TerminalNotificationMessage) -> Void)?
    var childReaped: TerminalChildReaped?
    var directory: String?
    var launchDirectory: String?
    var backgroundColor = NSColor.windowBackgroundColor

    var attentionEpisodes: [TerminalTabIndicator: UInt64] {
        attentionSnapshotReads += 1
        return episodes.current
    }

    var isRunning: Bool { launchPlan != nil && !isClosed && !didExit }
    var canLaunch: Bool { launchPlan == nil && !isClosed }

    init(frame: NSRect) {
        view = CompositionTerminalView(frame: frame)
    }

    func installAppearance(theme: TerminalTheme) {}
    func applyTheme(_ theme: TerminalTheme) {}
    func changeBackground(to color: NSColor) {
        backgroundColor = color
        onEvent?(.backgroundChanged)
    }
    func find(_ sender: NSMenuItem) {}
    func prepareFileInsertion() -> TerminalFileInsertion? { nil }
    func clearScrollback() {}
    func scrollbackExportData() -> Data { Data() }
    func zoomText(_ zoom: TerminalTextZoom) {}
    func applyFont(_ font: NSFont) {}
    func performHistoryAction(_ action: TerminalHistoryAction) {}

    func launch(_ plan: ShellLaunchPlan) {
        launchPlan = plan
    }

    func exit(_ code: Int32) {
        didExit = true
        onEvent?(.exited(code))
    }

    @discardableResult
    func close() -> TerminalChildReaped? {
        closeCalls += 1
        isClosed = true
        return childReaped
    }

    func directorySample() -> ShellDirectorySample {
        directoryReads += 1
        return ShellDirectorySample(
            launch: launchDirectory ?? launchPlan?.directory,
            current: isRunning ? directory : nil, hasChild: isRunning)
    }

    func foregroundActivity() -> TerminalForeground {
        isRunning ? .shell : .inactive
    }

    func closeActivity() -> TerminalCloseActivity {
        TerminalCloseActivity(foreground: foregroundActivity())
    }
}

private final class CompositionTerminalView: NSView {
    override var acceptsFirstResponder: Bool { true }
}

@MainActor
private final class DirectoryOcclusion {
    var isUnoccluded = true
}
