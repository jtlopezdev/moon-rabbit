import AppKit
import SwiftTerm
import Testing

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
        try await waitFor("both panes to print scrollback and live output") {
            [terminal, sibling].allSatisfy { scrollbackText($0).contains("live-tail") }
        }
        try prepareHistoricalSelection(in: terminal)
        let item = try app.item("Clear Scrollback", in: "Edit")
        #expect(item.keyEquivalent == "k" && item.keyEquivalentModifierMask == .command)
        try app.prepared.menuItem(item, in: app.root, target: app.delegate).activate {
            !terminal.canScroll
        }
        expectClearedHistory(in: terminal)
        #expect(scrollbackText(sibling).contains("archive-marker"))
        #expect(terminal.process.running && app.window.firstResponder === terminal)

        try Data().write(to: fixture.gate)
        try await waitFor("the live edge to follow new output without keyboard input") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains("new-live-tail")
        }
    }

    @Test
    func clearScrollbackLeavesAlternateAndHiddenNormalContentIntact() async throws {
        let fixture = ClearScrollbackFixture()
        let app = try HostedCommandWindow(fixture.plan)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: fixture.gate)
        }
        let controller = try await openAlternateScreen(in: app, gate: fixture.gate)
        let terminal = controller.terminal
        let item = try app.item("Clear Scrollback", in: "Edit")
        #expect(try !app.prepared.menuItem(item, in: app.root, target: app.delegate).enabled)
        try app.sendStaleAction(item)
        #expect(scrollbackText(terminal).contains("alternate marker"))
        #expect(
            String(decoding: terminal.getBufferAsData(kind: .normal), as: UTF8.self)
                .contains("archive-marker"))
    }

    @Test
    func clearScrollbackRechecksTheDisplayedBufferAfterValidation() async throws {
        let fixture = ClearScrollbackFixture()
        let app = try HostedCommandWindow(fixture.plan)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: fixture.gate)
        }
        let controller = try await openAlternateScreen(in: app, gate: fixture.gate)
        let terminal = controller.terminal
        try #require(terminal.findNext("alternate marker", scrollToResult: false))
        try #require(terminal.getSelection() == "alternate marker")
        let normal = terminal.getBufferAsData(kind: .normal)
        let visible = terminal.getBufferAsData()
        try #require(String(decoding: normal, as: UTF8.self).contains("archive-marker"))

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
            scrollbackText(terminal).contains("live-tail") && session.hasScrollableHistory
        }
        try #require(try app.command("Clear Scrollback", in: "Edit").enabled)
        // A single gate both releases the child and chooses its next screen.
        try Data("alternate".utf8).write(to: gate, options: .atomic)
        try await waitFor("the alternate screen to open") {
            scrollbackText(terminal).contains("alternate marker") && !terminal.canScroll
        }
        try #require(controller.activePane.session === session)
        try #require(!session.hasScrollableHistory)
        return controller
    }

    @Test
    func clearScrollbackLeavesPanesIntactWhileASheetIsAttached() async throws {
        let fixture = ClearScrollbackFixture()
        let app = AppFixture(fixture.plan)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        try await waitFor("the scrollback fixture to print its history") {
            scrollbackText(terminal).contains("live-tail") && terminal.canScroll
        }
        let item = try clearScrollbackItem(in: app)
        let alert = NSAlert()
        alert.beginSheetModal(for: window, completionHandler: nil)
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        item.menu?.update()
        #expect(!item.isEnabled)
        try sendClear(item, in: app)
        #expect(scrollbackText(terminal).contains("archive-marker"))
    }

    private func prepareHistoricalSelection(in terminal: LocalProcessTerminalView) throws {
        try #require(terminal.canScroll)
        terminal.scroll(toPosition: 0)
        terminal.setSelectionRange(start: Position(col: 0, row: 0), end: Position(col: 14, row: 0))
        try #require(terminal.getSelection() == "archive-marker")
        #expect(terminal.searchMatchSummary("archive-marker").total == 1)
    }

    private func expectClearedHistory(in terminal: LocalProcessTerminalView) {
        let text = scrollbackText(terminal)
        #expect(!text.contains("archive-marker") && text.contains("live-tail"))
        #expect(!terminal.canScroll && terminal.getSelection() == nil)
        #expect(terminal.searchMatchSummary("archive-marker").total == 0)
        let accessible = terminal.accessibilityValue() as? String
        #expect(accessible?.contains("archive-marker") == false)
    }

    private func clearScrollbackItem(in app: AppFixture) throws -> NSMenuItem {
        let edit = try #require(app.application.mainMenu?.item(withTitle: "Edit")?.submenu)
        let item = try #require(edit.item(withTitle: "Clear Scrollback"))
        #expect(item.target === app.delegate)
        #expect(item.keyEquivalent == "k" && item.keyEquivalentModifierMask == .command)
        return item
    }

    private func sendClear(_ item: NSMenuItem, in app: AppFixture) throws {
        let action = try #require(item.action)
        try #require(app.application.sendAction(action, to: item.target, from: item))
    }

    private func scrollbackText(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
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
