import AppKit
import AppKitTesting
import Synchronization
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func delayedChildKeepsOneWatchAndCountsEveryAttempt() throws {
        let session = CompositionSession(frame: .zero)
        let reaped = Mutex(false)
        session.childReaped = { reaped.withLock { $0 } }
        let probe = ShellProbe(makeSession: { _ in session })
        session.launch(compositionLaunchPlan)
        session.launch(compositionLaunchPlan)
        #expect(session.launchCalls == 2)

        let watch = try #require(session.close())
        #expect(!watch() && probe.endings.isEmpty)
        #expect(session.close() == nil)
        #expect(session.closeCalls == 2)
        reaped.withLock { $0 = true }
        #expect(watch() && probe.endings.isEmpty)
        session.exit(7)
        session.exit(0)
        #expect(probe.endings == [.exited(7)])
    }

    @Test
    func appOpensNativeTabsWithIndependentInjectedSessions() async throws {
        let plan = ShellLaunchPlan.login(shell: "/bin/sh", homeDirectory: "/private/tmp")
        let sessions = CompositionSessions()
        let app = AppFixture(plan, makeSession: sessions.make)
        defer { app.close() }
        #expect(sessions.created.count == 1)
        let first = try #require(sessions.created.first)
        let firstWindow = try #require(app.delegate.controllers.first?.window)
        #expect(first.view.window === firstWindow)
        #expect(first.launchPlan == plan)
        #expect(first.launchCalls == 1)

        first.directory = "/private/var"
        try app.press("t", keyCode: 17, in: firstWindow)
        try #require(sessions.created.count == 2)
        let tab = try #require(sessions.created.last)
        let tabWindow = try #require(app.delegate.controllers.last?.window)
        #expect(tab.view.window === tabWindow)
        #expect(tab.launchPlan == plan.inheriting("/private/var"))
        #expect(sessions.created.map(\.launchCalls) == [1, 1])
        #expect(firstWindow.tabGroup?.selectedWindow === tabWindow)

        tab.onEvent?(.titleChanged("Injected title"))
        await drainTerminalCallbacks()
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
        try await expectHiddenDirectoryIsSkipped(in: window, session: session, poll: poll)

        window.makeKeyAndOrderFront(nil)
        try await waitFor("a directory title update when the window is revealed") {
            window.title == "var"
        }
        try await expectOccludedDirectoryIsSkipped(
            in: window, controller: controller, session: session, occlusion: occlusion, poll: poll)
    }

    private func expectHiddenDirectoryIsSkipped(
        in window: NSWindow, session: CompositionSession, poll: DirectoryPoll
    ) async throws {
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let hiddenReads = session.directoryReads
        session.directory = "/private/var"
        try await poll.advance()
        #expect(session.directoryReads == hiddenReads)
        #expect(window.title == "tmp")
        try host.checkIsolation()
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
private final class DirectoryOcclusion {
    var isUnoccluded = true
}
