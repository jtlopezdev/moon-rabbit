import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func clearingScrollbackPreservesLiveRowsAndResumesFollowingOutput() async throws {
        let fixture = ClearScrollbackFixture()
        let app = try HostedCommandWindow(fixture.plan)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: fixture.gate)
        }
        let sibling = app.controller.terminal
        try app.split(.right)
        let terminal = app.controller.terminal
        try await eventually(
            [terminal, sibling].allSatisfy { $0.transcript.contains("live-tail") })
        try prepareHistoricalSelection(in: terminal)
        let item = try app.item("Clear Scrollback", in: "Edit")
        #expect(item.keyEquivalent == "k" && item.keyEquivalentModifierMask == .command)
        try app.prepared.menuItem(item, in: app.root, target: app.delegate).activate {
            !terminal.canScroll
        }
        expectClearedHistory(in: terminal)
        #expect(sibling.transcript.contains("archive-marker"))
        #expect(terminal.process.running && app.window.firstResponder === terminal)

        try Data().write(to: fixture.gate)
        try await terminal.expectVisibleLine("new-live-tail")
    }

    @Test
    func clearScrollbackRechecksBothMenuAndSessionOnTheAlternateScreen() async throws {
        let fixture = ClearScrollbackFixture()
        let app = try HostedCommandWindow(fixture.plan)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: fixture.gate)
        }
        let controller = try await openAlternateScreen(in: app, gate: fixture.gate)
        let terminal = controller.terminal
        let normal = terminal.getBufferAsData(kind: .normal)
        let visible = terminal.getBufferAsData()
        try #require(String(decoding: normal, as: UTF8.self).contains("archive-marker"))
        let item = try app.item("Clear Scrollback", in: "Edit")
        #expect(try !app.prepared.menuItem(item, in: app.root, target: app.delegate).enabled)
        try app.sendStaleAction(item)
        #expect(terminal.transcript.contains("alternate marker"))
        #expect(terminal.getBufferAsData(kind: .normal) == normal)
        #expect(terminal.getBufferAsData() == visible)
        try #require(terminal.findNext("alternate marker", scrollToResult: false))
        try #require(terminal.getSelection() == "alternate marker")

        // The child can switch buffers between validation and the session call.
        controller.activePane.session.clearScrollback()
        #expect(terminal.getBufferAsData(kind: .normal) == normal)
        #expect(terminal.getBufferAsData() == visible)
        #expect(terminal.getSelection() == "alternate marker")
    }

    private func openAlternateScreen(in app: HostedCommandWindow, gate: URL) async throws
        -> TerminalWindowController
    {
        let controller = app.controller
        let terminal = controller.terminal
        let session = controller.activePane.session
        try await waitFor("the normal history to finish printing") {
            terminal.transcript.contains("live-tail") && session.hasScrollableHistory
        }
        try #require(try app.command("Clear Scrollback", in: "Edit").enabled)
        // A single gate both releases the child and chooses its next screen.
        try Data("alternate".utf8).write(to: gate, options: .atomic)
        try await waitFor("the alternate screen to open") {
            terminal.transcript.contains("alternate marker") && !terminal.canScroll
        }
        try #require(controller.activePane.session === session)
        try #require(!session.hasScrollableHistory)
        return controller
    }

    @Test
    func clearScrollbackLeavesPanesIntactWhileASheetIsAttached() async throws {
        let fixture = ClearScrollbackFixture()
        let (app, controller, window) = try AppFixture(fixture.plan).openWindow()
        let terminal = controller.terminal
        try await eventually(terminal.transcript.contains("live-tail") && terminal.canScroll)
        let item = try clearScrollbackItem(in: app)
        try blockInput(in: window)
        item.menu?.update()
        #expect(!item.isEnabled)
        try app.dispatch(item)
        #expect(terminal.transcript.contains("archive-marker"))
    }

    private func prepareHistoricalSelection(in terminal: LocalProcessTerminalView) throws {
        try #require(terminal.canScroll)
        terminal.scroll(toPosition: 0)
        terminal.setSelectionRange(start: Position(col: 0, row: 0), end: Position(col: 14, row: 0))
        try #require(terminal.getSelection() == "archive-marker")
        #expect(terminal.searchMatchSummary("archive-marker").total == 1)
    }

    private func expectClearedHistory(in terminal: LocalProcessTerminalView) {
        let text = terminal.transcript
        #expect(!text.contains("archive-marker") && text.contains("live-tail"))
        #expect(!terminal.canScroll && terminal.getSelection() == nil)
        #expect(terminal.searchMatchSummary("archive-marker").total == 0)
        let accessible = terminal.accessibilityValue() as? String
        #expect(accessible?.contains("archive-marker") == false)
    }

    private func clearScrollbackItem(in app: AppFixture) throws -> NSMenuItem {
        let item = try app.item("Clear Scrollback", in: "Edit")
        #expect(item.target === app.delegate)
        #expect(item.keyEquivalent == "k" && item.keyEquivalentModifierMask == .command)
        return item
    }

}

struct ClearScrollbackFixture {
    let gate = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    var plan: ShellLaunchPlan {
        let script = #"""
            /bin/stty -echo || exit 1
            printf 'archive-marker\n'
            line=0
            while [ "$line" -lt 140 ]; do
                printf 'row:%03d\n' "$line"
                line=$((line + 1))
            done
            printf 'live-tail\n'
            while [ ! -e "$1" ]; do /bin/sleep .02; done
            printf 'new-live-tail\n'
            if [ -s "$1" ]; then
                printf '\033[?1049h\033[Halternate marker\n'
            fi
            IFS= read -r line
            """#
        return ShellLaunchPlan(
            executable: "/bin/sh",
            arguments: ["-c", script, "clear-scrollback-fixture", gate.path],
            argumentZero: "sh", directory: "/private/tmp")
    }
}

extension TerminalWindowTests {
    @Test
    func scrollbackRetainsEarlierBuildOutputAndEvictsOldLines() async throws {
        let child = shellFixture(
            #"""
            /usr/bin/jot -w 'history-%05d' 25000 1
            printf 'history-ready\n'
            IFS= read -r line
            """#)
        let controller = TerminalWindowController()
        _ = try #require(controller.window).scoped()
        controller.open(child)
        let terminal = controller.terminal
        try await terminal.expectVisibleLine("history-ready")
        let live = try #require(
            terminal.terminalContentSnapshot(region: .history(maximumScrollbackRows: 0)))
        let firstRetained = live.liveTopRow - 20_000
        let boundary = try #require(
            terminal.terminalContentSnapshot(
                region: .rows((firstRetained - 1)..<(firstRetained + 1))))
        #expect(boundary.capturedRange == firstRetained..<(firstRetained + 1))
        #expect(boundary.rows.first?.text.hasPrefix("history-") == true)
    }
}
