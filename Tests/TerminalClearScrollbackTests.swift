import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func clearingScrollbackPreservesLiveRowsAndResumesFollowingOutput() async throws {
        let fixture = ClearScrollbackFixture()
        let app = AppFixture(fixture.plan)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: fixture.gate)
        }
        let controller = try #require(app.delegate.controllers.first)
        let sibling = controller.terminal
        let terminal = try app.splitRight(in: controller)
        try await waitFor("both panes to print scrollback and live output") {
            [terminal, sibling].allSatisfy { scrollbackText($0).contains("live-tail") }
        }
        try prepareHistoricalSelection(in: terminal)
        let item = try clearScrollbackItem(in: app)
        let active = try #require(terminal as? SystemAppearanceTerminalView)
        #expect(active.validateUserInterfaceItem(item))
        try performClear(item, in: terminal, app: app)
        expectClearedHistory(in: terminal)
        #expect(scrollbackText(sibling).contains("archive-marker"))
        #expect(terminal.process.running && controller.window?.firstResponder === terminal)

        try Data().write(to: fixture.gate)
        try await waitFor("the live edge to follow new output without keyboard input") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains("new-live-tail")
        }
    }

    @Test
    func clearScrollbackLeavesAlternateAndHiddenNormalContentIntact() async throws {
        let fixture = ClearScrollbackFixture()
        let app = AppFixture(fixture.plan)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: fixture.gate)
        }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        try await waitFor("the normal history to finish printing") {
            scrollbackText(terminal).contains("live-tail")
        }
        try Data().write(to: fixture.gate)
        terminal.send(txt: "alternate\n")
        try await waitFor("the alternate screen to open") {
            scrollbackText(terminal).contains("alternate marker") && !terminal.canScroll
        }
        let item = try clearScrollbackItem(in: app)
        let active = try #require(terminal as? SystemAppearanceTerminalView)
        #expect(!active.validateUserInterfaceItem(item))
        try performClear(item, in: terminal, app: app)
        #expect(scrollbackText(terminal).contains("alternate marker"))
        #expect(
            String(decoding: terminal.getBufferAsData(kind: .normal), as: UTF8.self)
                .contains("archive-marker"))
    }

    @Test
    func clearScrollbackLeavesPanesIntactWhileASheetIsAttached() async throws {
        let fixture = ClearScrollbackFixture()
        let app = AppFixture(fixture.plan)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = try #require(controller.terminal as? SystemAppearanceTerminalView)
        try await waitFor("the scrollback fixture to print its history") {
            scrollbackText(terminal).contains("live-tail") && terminal.canScroll
        }
        let item = try clearScrollbackItem(in: app)
        let alert = NSAlert()
        alert.beginSheetModal(for: window, completionHandler: nil)
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        #expect(!terminal.validateUserInterfaceItem(item))
        try performClear(item, in: terminal, app: app)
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
        #expect(item.target == nil)
        #expect(item.keyEquivalent == "k" && item.keyEquivalentModifierMask == .command)
        return item
    }

    private func performClear(
        _ item: NSMenuItem, in terminal: LocalProcessTerminalView, app: AppFixture
    ) throws {
        let action = try #require(item.action)
        try #require(app.application.sendAction(action, to: terminal, from: item))
    }

    private func scrollbackText(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
    }
}

private struct ClearScrollbackFixture {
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
            if IFS= read -r line && [ "$line" = alternate ]; then
                printf '\033[?1049h\033[Halternate marker\n'
                IFS= read -r line
            fi
            """#
        return ShellLaunchPlan(
            executable: "/bin/sh",
            arguments: ["-c", script, "clear-scrollback-fixture", gate.path],
            argumentZero: "sh", directory: "/private/tmp")
    }
}
