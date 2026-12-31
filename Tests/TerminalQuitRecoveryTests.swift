import AppKitTesting
import Darwin
import Synchronization

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func quitTimeoutAnnouncesTheKeyWindowOnlyOnce() throws {
        let app = AppFixture(.emptyScript, makeSession: CompositionSessions().make).scoped()
        let first = try #require(app.delegate.controllers.first?.terminalWindow)
        try app.press(.newTab, in: first)
        let key = try #require(app.delegate.controllers.last?.terminalWindow)
        try #require(first.tabGroup?.selectedWindow === key)
        try app.press(.splitRight, in: key)
        for controller in app.delegate.controllers { controller.closeSession() }
        let recorder = AnnouncementRecorder()
        let message =
            "Quit timed out. Both sessions are closed.\nPress Command-N to open a new window."
        first.showQuitTimeout(keyWindow: key, announce: recorder.record)
        recorder.expectMessages([], in: key)
        for _ in 0..<2 {
            key.showQuitTimeout(keyWindow: key, announce: recorder.record)
            recorder.expectMessages([message], in: key)
        }
        // Keep the native tab selection through delivery, then borrow the replacement content.
        key.orderOut(nil)
        let host = try AppKitHost(window: key).scoped()
        let notice = try host.staticText(message)
        #expect(notice.atLookup.value == message)
        let layout = try notice.textLayout
        #expect(layout.fitsWithoutClipping, "\(layout)")
        try recorder.expectMessages([message], in: host)
    }

    @Test
    func timedOutSplitStopsTakingInputAndClosesWithCommandW() async throws {
        let input = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: input) }
        let gate = DispatchGroup()
        gate.enter()
        var notified = false
        defer { if !notified { gate.leave() } }
        let app = gatedSplit(recording: input, gate: gate)
        defer { app.close() }
        let (controller, window) = try app.firstWindow()
        let first = controller.terminal
        let held = try app.splitRight(in: controller)
        try await waitFor("both shells to ignore TERM") {
            [first, held].allSatisfy(shellReady) && !controller.requiresCloseConfirmation
        }
        let (primaryPID, pid) = (first.process.shellPid, held.process.shellPid)
        try timeOutQuit(app)
        #expect(kill(primaryPID, 0) == -1 && errno == ESRCH)
        try #require(kill(pid, 0) == 0)
        #expect(controller.terminalPanes.map(\.session.isClosed) == [true, true])
        try checkClosedSplit(in: app, controller: controller)
        try await openFreshShellAndDismissSplit(in: app, split: window)
        notified = true
        gate.leave()
        try await waitFor("held child to be reaped") { kill(pid, 0) == -1 && errno == ESRCH }
        #expect(try String(contentsOf: input, encoding: .utf8) == "n\n")
    }

    private func gatedSplit(recording input: URL, gate: DispatchGroup) -> AppFixture {
        var count = 0
        return AppFixture(shutdownShell(recording: input)) { frame in
            count += 1
            guard count == 2 else { return startupSession(frame) }
            let process = TerminalProcess { gate.notify(queue: .global(), execute: $0) }
            return PrismSession(frame: frame, process: process)
        }
    }

    private func shutdownShell(recording input: URL) -> ShellLaunchPlan {
        shellFixture(
            #"""
            trap '' TERM HUP
            printf 'ready\n'
            while IFS= read -r line; do
                printf '%s\n' "$line" >> '\#(input.path)'
                case "$line" in
                    n) printf 'received:n\n'; exit 0 ;;
                    finish) exit 0 ;;
                esac
            done
            """#)
    }

    private func shellReady(_ terminal: PrismTerminalView) -> Bool {
        terminal.visibleLines.contains("ready")
    }

    private func checkClosedSplit(in app: AppFixture, controller: TerminalWindowController) throws {
        let window = try #require(controller.window)
        #expect(app.delegate.canCloseFromMenu)
        #expect(!controller.canFocusOtherPane)
        #expect(!app.delegate.canShowPanePicker)
        #expect(controller.paneCommandSession == nil)
        #expect(controller.paneViews.allSatisfy { $0.window == nil })
        #expect(!controller.paneViews.contains { window.firstResponder === $0 })
        window.sendEvent(try app.keyEvent("x", keyCode: 7, in: window, modifiers: []))
        window.sendEvent(try app.keyEvent("\r", keyCode: 36, in: window, modifiers: []))
        let font = controller.terminal.font
        try selectTerminalFont("Menlo", in: app)
        controller.applyTheme(.mercuryMist)
        #expect(controller.terminal.font == font)
        #expect(window.backgroundColor == .windowBackgroundColor)
        try expectQuitRecovery(in: window, status: "Both sessions are closed.")
    }

    func expectQuitRecovery(in window: NSWindow, status: String) throws {
        let content = try #require(window.contentView)
        content.layoutSubtreeIfNeeded()
        let label = try #require(content.subviews.first as? NSTextField)
        let cell = try #require(label.cell)
        #expect(cell.accessibilityRole() == .staticText)
        #expect(
            cell.accessibilityValue() as? String
                == "Quit timed out. \(status)\nPress Command-N to open a new window.")
        window.setFrame(NSRect(origin: window.frame.origin, size: window.minSize), display: true)
        content.layoutSubtreeIfNeeded()
        let available = NSRect(
            x: 0, y: 0, width: label.bounds.width, height: .greatestFiniteMagnitude)
        #expect(!label.visibleRect.isEmpty)
        #expect(label.visibleRect.height >= cell.cellSize(forBounds: available).height)
    }

    private func openFreshShellAndDismissSplit(in app: AppFixture, split: NSWindow) async throws {
        try app.press(.newWindow, in: split)
        try #require(app.delegate.controllers.count == 2)
        #expect(app.delegate.canShowPanePicker)
        let fresh = try #require(app.delegate.controllers.last)
        let terminal = fresh.terminal
        try await waitFor("the new shell") { shellReady(terminal) }
        split.makeKeyAndOrderFront(nil)
        try app.press(.close, in: split)
        #expect(!split.isVisible)
        #expect(app.delegate.controllers == [fresh])
        try #require(fresh.window).makeKeyAndOrderFront(nil)
        try app.type("n", keyCode: 45, in: terminal)
        try app.type(.enter, in: terminal)
        try await waitFor("the fresh shell to acknowledge input") {
            !terminal.process.running && terminal.visibleLines.contains("received:n")
        }
    }

    @Test(arguments: [false, true])
    func retrySavesOnlyTheRemainingWorkspace(replaceSplit: Bool) throws {
        let defaults = AppFixture.isolatedDefaults()
        let sessions = CompositionSessions(directory: "/private/var")
        let app = AppFixture(.emptyScript, defaults: defaults, makeSession: sessions.make).scoped()
        let split = try #require(app.delegate.controllers.first?.terminalWindow)
        split.setCustomTabTitle("Project")
        try app.press(.splitRight, in: split)
        try #require(sessions.created.count == 2)
        sessions.created[1].directory = "/private/etc"
        let fraction = try setOffCenterDivider(in: split)
        let reaped = Mutex(false)
        sessions.created[0].childReaped = { reaped.withLock { $0 } }
        let previous = Data(#"{"version":1,"directories":["/private/etc"],"selectedTab":0}"#.utf8)
        defaults.set(previous, forKey: "terminalWorkspace")
        try timeOutQuit(app)
        #expect(defaults.data(forKey: "terminalWorkspace") == previous)
        #expect(sessions.created.map(\.closeCalls) == [1, 1])
        #expect(split.title == "Project")
        if replaceSplit { try replaceTimedOutSplit(split, in: app, sessions: sessions) }
        try retryQuit(app, reaped: reaped, defaults: defaults, previous: previous)
        #expect(sessions.created.allSatisfy { $0.closeCalls == 1 })
        let saved = try readQuitWorkspace(in: defaults)
        try checkSavedWorkspace(saved, replaced: replaceSplit, fraction: fraction)
    }

    private func setOffCenterDivider(in window: TerminalWindow) throws -> Double {
        window.layoutTerminalPanes(dividerFraction: 0.32, minimumViewportSizes: [])
        let fraction = try #require(window.splitDividerFraction)
        try #require(abs(fraction - 0.32) < 0.01)
        return fraction
    }

    private func replaceTimedOutSplit(
        _ split: NSWindow, in app: AppFixture, sessions: CompositionSessions
    ) throws {
        try app.press(.newTab, in: split)
        try #require(sessions.created.count == 3)
        try #require(split.tabGroup?.windows.count == 2)
        sessions.created[2].directory = "/private/tmp"
        split.revealTerminalTab()
        try app.press(.close, in: split)
        #expect(!split.isVisible)
        #expect(sessions.created.map(\.closeCalls) == [1, 1, 0])
    }

    private func retryQuit(
        _ app: AppFixture, reaped: borrowing Mutex<Bool>, defaults: UserDefaults, previous: Data
    ) throws {
        var replies: [Bool] = []
        try #require(app.delegate.requestTermination { replies.append($0) } == .terminateLater)
        #expect(replies.isEmpty)
        #expect(defaults.data(forKey: "terminalWorkspace") == previous)
        reaped.withLock { $0 = true }
        runAppTerminationLoop { !replies.isEmpty }
        try #require(replies == [true])
        #expect(defaults.data(forKey: "terminalWorkspace") == previous)
        let notification = Notification(name: NSApplication.willTerminateNotification)
        app.delegate.applicationWillTerminate(notification)
        app.delegate.applicationWillTerminate(notification)
    }

    private func checkSavedWorkspace(
        _ snapshot: TerminalWorkspaceSnapshot, replaced: Bool, fraction: Double
    ) throws {
        try #require(snapshot.groups.count == 1)
        let group = snapshot.groups[0]
        if replaced {
            #expect(group.directories == ["/private/tmp"])
            #expect(group.splits == nil)
            #expect(group.customTabTitles == nil)
        } else {
            #expect(group.directories == ["/private/var"])
            #expect(group.customTabTitles?[0] == "Project")
            let split = try #require(group.splits?[0])
            #expect(split.direction == .right)
            #expect(split.directory == "/private/etc")
            #expect(split.selectsSecondary)
            #expect(split.dividerFraction == fraction)
        }
    }

    @Test
    func exitedShellsStillCloseOnePaneAtATime() throws {
        let sessions = CompositionSessions()
        let (app, controller, window) = try AppFixture(.emptyScript, makeSession: sessions.make)
            .openWindow()
        try app.press(.splitRight, in: window)
        try #require(sessions.created.count == 2)
        for session in sessions.created { session.exit(0) }
        #expect(controller.canFocusOtherPane)
        try app.press(.close, in: window)
        #expect(window.isVisible)
        #expect(window.firstResponder === sessions.created[0].view)
        #expect(sessions.created.map(\.closeCalls) == [0, 1])
    }
}
