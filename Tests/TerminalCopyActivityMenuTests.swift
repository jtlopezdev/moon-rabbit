// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func copyActivityControlsWorkInTheNativeApplicationMenu() async throws {
        let fixture = try ActivityFixture().scoped()
        let activity = fixture.activity
        for (index, outcome) in TerminalCopyActivity.Outcome.allCases.enumerated() {
            for _ in 0...index { activity.record(outcome) }
        }
        let snapshot = try await inspectActivity(fixture, paused: false, counts: [1, 2, 3, 4])
        activity.record(.writeAccepted)
        try await pressActivityButton("Pause Counting", in: snapshot, fixture: fixture)
        activity.record(.noSelection)
        #expect(activity.isPaused && activity.count(.noSelection) == 2)
        let paused = try await inspectActivity(fixture, paused: true, counts: [2, 2, 3, 4])
        try await pressActivityButton("Reset Counts", in: paused, fixture: fixture)
        #expect(activity.isPaused && activity.count(.writeAccepted) == 0)
        let reset = try await inspectActivity(fixture, paused: true)
        try await pressActivityButton("Resume Counting", in: reset, fixture: fixture)
        #expect(!activity.isPaused)
        activity.record(.writeFailed)
        #expect(activity.count(.writeFailed) == 1)
        let terminal = try #require(fixture.app.delegate.controllers.first?.terminalView)
        #expect(fixture.window.firstResponder === terminal)
        #expect(fixture.window.accessibilityFocusedUIElement as? NSView === terminal)
    }

    @Test
    func copyActivityCanBeDismissedWithoutChangingItsSettings() async throws {
        let fixture = try ActivityFixture().scoped()
        fixture.activity.record(.writeAccepted)
        let saved = fixture.defaults.persistentDomain(forName: fixture.suite) as? NSDictionary
        let sheet = try await inspectActivity(fixture, paused: false, counts: [1, 0, 0, 0])
        fixture.app.delegate.newWindow(nil)
        let other = try #require(fixture.app.delegate.controllers.last?.window)
        try #require(other !== fixture.window)
        fixture.app.delegate.selectWindow(other)
        try #require(
            fixture.app.delegate.activeController?.window === other && other.canPresentSheet)
        fixture.menu.update()
        #expect(!fixture.item.isEnabled)
        let action = try #require(fixture.item.action)
        try #require(fixture.app.application.sendAction(action, to: fixture.item.target, from: nil))
        #expect(other.attachedSheet == nil)
        try fixture.app.sendEscape(to: sheet)
        try await waitFor("Escape to close Copy Activity") { fixture.window.attachedSheet == nil }
        fixture.menu.update()
        #expect(fixture.item.isEnabled && !fixture.activity.isPaused)
        #expect(fixture.defaults.persistentDomain(forName: fixture.suite) as? NSDictionary == saved)
    }

    private func inspectActivity(
        _ fixture: ActivityFixture, paused: Bool, counts: [Int] = [0, 0, 0, 0]
    )
        async throws -> NSWindow
    {
        fixture.menu.update()
        try #require(fixture.item.isEnabled && fixture.item.isAccessibilityEnabled())
        fixture.menu.performActionForItem(at: fixture.menu.index(of: fixture.item))
        let window = fixture.window
        try await waitFor("Copy Activity sheet") { window.attachedSheet?.isVisible == true }
        let sheet = try #require(window.attachedSheet)
        let content = try #require(sheet.contentView)
        let values = staticTextValues(in: sheet).joined(separator: "\n").components(
            separatedBy: "\n")
        let visible = textValues(in: content).joined(separator: "\n").components(separatedBy: "\n")
        let expected = [
            paused ? "Counting is paused" : "Counting is on", "Writes accepted  \(counts[0])",
            "No selection  \(counts[1])", "Empty selection  \(counts[2])",
            "Writes failed  \(counts[3])",
        ]
        for label in expected {
            #expect(values.contains(label))
            #expect(visible.contains(label))
        }
        let done = try accessibleAlertButton("Done", in: content)
        #expect(sheet.defaultButtonCell?.controlView === done)
        let reset = try accessibleAlertButton("Reset Counts", in: content)
        #expect(reset.hasDestructiveAction)
        return sheet
    }

    private func pressActivityButton(_ title: String, in sheet: NSWindow, fixture: ActivityFixture)
        async throws
    {
        let content = try #require(sheet.contentView)
        try accessibleAlertButton(title, in: content).performClick(nil)
        try await waitFor("the activity sheet to close") { fixture.window.attachedSheet == nil }
        await drainTerminalCallbacks()
    }
}

@MainActor
private struct ActivityFixture: TestFixture {
    let suite = UUID().uuidString
    let defaults: UserDefaults
    let activity: TerminalCopyActivity
    let app: AppFixture
    let menu: NSMenu
    let item: NSMenuItem
    let window: NSWindow

    init() throws {
        defaults = AppFixture.isolatedDefaults(suiteName: suite)
        activity = TerminalCopyActivity(defaults: defaults)
        activity.isPaused = false
        let delegate = TerminalApplicationDelegate(
            launchPlan: shellFixture("IFS= read -r reply"), defaults: AppFixture.isolatedDefaults(),
            makeSession: startupSession)
        #expect(delegate.makeApplicationMenu().item(withTitle: "Copy Activity…") == nil)
        delegate.copyActivity = activity
        let fixture = AppFixture(unlaunched: delegate)
        fixture.finishLaunching()
        do {
            menu = try #require(fixture.application.mainMenu?.items.first?.submenu)
            item = try #require(menu.item(withTitle: "Copy Activity…"))
            window = try #require(delegate.controllers.first?.window)
            app = fixture
        } catch {
            fixture.close()
            throw error
        }
        #expect(menu.item(withTitle: "Quit Moon Rabbit") != nil)
    }

    func close() {
        if let sheet = window.attachedSheet { window.endSheet(sheet) }
        app.close()
        defaults.removePersistentDomain(forName: suite)
    }
}

extension TerminalWindowTests {
    @Test
    func copyTotalsRespectPauseAcrossNestedPasteboardCalls() async throws {
        let fixture = CopyRoutingFixture().scoped()
        let controller = try #require(fixture.app.delegate.controllers.first)
        let view = controller.terminal
        _ = try await fixture.selectOutput(in: view, board: fixture.left)
        let activity = fixture.activity
        for startPaused in [true, false] {
            activity.isPaused = startPaused
            view.attemptCopy(using: activity) { _ in
                activity.isPaused = true
                activity.isPaused = false
                return true
            }
            #expect(activity.runtime.events.isEmpty)
            #expect(activity.count(.writeAccepted) == 0)
        }
        view.attemptCopy(using: activity) { _ in
            activity.runtime.clear()
            return true
        }
        #expect(activity.runtime.events.isEmpty)
        #expect(activity.count(.writeAccepted) == 1)
    }

    @Test
    func copyReportsSelectionLossBetweenValidationAndDispatch() async throws {
        let fixture = CopyRoutingFixture().scoped()
        let controller = try #require(fixture.app.delegate.controllers.first)
        let terminal = controller.terminal
        _ = try await fixture.selectOutput(in: terminal, board: fixture.left)
        let menu = try await CopyMenu(fixture.app, in: controller)
        let before = fixture.left.changeCount
        try menu.validate(for: terminal)
        terminal.select(0..<0)
        menu.chooseCopy()
        fixture.expectUntouched(fixture.left, since: before)
        try await checkCopyWarning(
            menu, app: fixture.app, title: "Nothing Copied",
            detail: "The selection has no text to copy. The clipboard is unchanged.")
        #expect(fixture.activity.count(.noSelection) == 1)
        fixture.expectUntouched(fixture.left, since: before)
        let outcomes = TerminalCopyActivity.Outcome.allCases
        let counts = outcomes.map(fixture.activity.count)
        try menu.pressDisabledCopy(in: fixture.app)
        #expect(outcomes.map(fixture.activity.count) == counts)
        fixture.expectUntouched(fixture.left, since: before)
        try await fixture.checkInput(in: [terminal])
    }

    @Test
    func rejectedCopyReportsFailureWithoutRetryOrRollback() async throws {
        let fixture = CopyRoutingFixture().scoped()
        let controller = try #require(fixture.app.delegate.controllers.first)
        let terminal = controller.terminal
        let board = fixture.left
        let selection = try await fixture.selectOutput(in: terminal, board: board)
        let menu = try await CopyMenu(fixture.app, in: controller)
        try menu.validate(for: terminal)
        var attempts = [String]()
        terminal.attemptCopy(using: fixture.activity) { text in
            attempts.append(text)
            board.clearContents()
            #expect(board.setString("another writer", forType: .string))
            return false
        }
        let after = board.changeCount
        try await checkCopyWarning(
            menu, app: fixture.app, title: "Copy Failed",
            detail: "The clipboard may be empty. Try copying again.")
        #expect(attempts == [selection])
        #expect(board.changeCount == after && board.string(forType: .string) == "another writer")
        #expect(fixture.activity.count(.writeFailed) == 1)
        #expect(fixture.activity.count(.writeAccepted) == 0)
        try await fixture.checkInput(in: [terminal])
    }

    private func checkCopyWarning(
        _ menu: CopyMenu, app: AppFixture, title: String, detail: String
    ) async throws {
        try await waitFor("Copy warning") { menu.window.attachedSheet?.isVisible == true }
        let sheet = try #require(menu.window.attachedSheet)
        let content = try #require(sheet.contentView)
        for line in [title, detail] {
            #expect(staticTextValues(in: sheet).contains(line))
            #expect(textValues(in: content).contains(line))
        }
        let button = try accessibleAlertButton("OK", in: content)
        #expect(sheet.defaultButtonCell?.controlView === button)
        try app.sendEscape(to: sheet)
        try await eventually(menu.window.attachedSheet == nil && menu.window.isKeyWindow)
        try menu.checkFocus(menu.controller.terminal)
    }
}

extension PrismTerminalView {
    fileprivate func attemptCopy(using activity: TerminalCopyActivity, write: (String) -> Bool) {
        activity.copySelection(
            from: self, isOpen: canCopy, selection: { selectedPlainText }, write: write)
    }
}
