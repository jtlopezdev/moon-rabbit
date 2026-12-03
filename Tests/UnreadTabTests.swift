import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func backgroundOutputClearsOnSelectionAndRearmsWhenHiddenAgain() async throws {
        let app = AppFixture(unreadFixture)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        try await writeLine("visible", in: first.terminal)
        let second = try await openUnreadTestTab(from: window, in: app)
        let selected = try #require(second.window)
        try await writeLine("foreground", in: second.terminal)
        #expect(selected.tab.accessoryView == nil)
        #expect(window.tab.accessoryView == nil)

        try await writeLine("hidden", in: first.terminal)
        try await awaitNewOutput(in: window)
        let group = try #require(window.tabGroup)
        group.selectedWindow = window
        try await waitFor("selecting the tab to clear its unread indicator") {
            window.tab.accessoryView == nil
        }
        group.selectedWindow = selected
        #expect(window.tab.accessoryView == nil)
        try await writeLine("hidden-again", in: first.terminal)
        try await awaitNewOutput(in: window)
        group.selectedWindow = window
        try await waitFor("selecting the tab again to clear its new batch of output") {
            group.selectedWindow === window && window.tab.accessoryView == nil
        }
    }

    @Test
    func detachingAndMergingTabsUpdatesUnreadTracking() async throws {
        let app = AppFixture(unreadFixture)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        try await writeLine("visible", in: first.terminal)
        let second = try await openUnreadTestTab(from: window, in: app)
        let detached = try #require(second.window)
        try await writeLine("before-detach", in: first.terminal)
        try await awaitNewOutput(in: window)
        detached.moveTabToNewWindow(nil)
        try await waitFor("both standalone windows to be visible and clear") {
            window.tabGroup?.windows.contains(detached) != true && window.isVisible
                && detached.isVisible && window.tab.accessoryView == nil
        }
        try await writeLine("standalone-first", in: first.terminal)
        try await writeLine("standalone-second", in: second.terminal)
        #expect(window.tab.accessoryView == nil && detached.tab.accessoryView == nil)
        let group = try await merge(detached, with: window)
        group.selectedWindow = window
        try await writeLine("after-merge", in: second.terminal)
        try await awaitNewOutput(in: detached)
        group.selectedWindow = detached
        try await waitFor("selection in the merged group to clear unread output") {
            detached.tab.accessoryView == nil
        }
    }

    private func merge(_ detached: NSWindow, with window: NSWindow) async throws -> NSWindowTabGroup
    {
        window.addTabbedWindow(detached, ordered: .above)
        try await waitFor("the two windows to share a native tab group again") {
            detached.tabGroup?.windows.contains(window) == true
        }
        return try #require(detached.tabGroup)
    }

    @Test
    func eitherPaneCanMarkAnUnselectedTab() async throws {
        let app = AppFixture(unreadFixture)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        let left = first.terminal
        let right = try app.splitRight(in: first)
        try await writeLine("left-visible", in: left)
        try await writeLine("right-visible", in: right)
        #expect(window.tab.accessoryView == nil)
        let second = try await openUnreadTestTab(from: window, in: app)
        let selected = try #require(second.window)
        let group = try #require(window.tabGroup)
        for pane in [left, right] {
            group.selectedWindow = selected
            try await writeLine("split-background", in: pane)
            try await awaitNewOutput(in: window)
            group.selectedWindow = window
            try await waitFor("visiting either pane's tab to clear its unread state") {
                window.tab.accessoryView == nil
            }
        }
    }

    @Test
    func needsInputTakesPrecedenceOverUnreadOutputUntilWorkResumes() async throws {
        let app = AppFixture(unreadFixture)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        try await writeLine("visible", in: first.terminal)
        _ = try await openUnreadTestTab(from: window, in: app)
        try await writeLine("hidden", in: first.terminal)
        try await awaitNewOutput(in: window)
        #expect(window.subtitle.isEmpty)
        first.terminal.send(txt: "blocked\n")
        try await waitFor("the blocked agent to replace the unread indicator") {
            first.needsInput && window.tab.accessoryView?.toolTip == "Needs Input"
        }
        #expect(window.subtitle == "Needs Input")
        try await writeLine("still-waiting", in: first.terminal)
        #expect(window.tab.accessoryView?.toolTip == "Needs Input")
        first.terminal.send(txt: "working\n")
        try await waitFor("the unread indicator to return after work resumes") {
            !first.needsInput && window.tab.accessoryView?.toolTip == "New output"
        }
        #expect(window.subtitle.isEmpty)
    }

    private var unreadFixture: ShellLaunchPlan {
        shellFixture(
            #"""
            stty -echo || exit 1
            while IFS= read -r command; do
                case "$command" in
                    blocked|working) printf '\033]7501;app=codex:state=%s\007' "$command" ;;
                    *) printf 'fixture-%s\n' "$command" ;;
                esac
            done
            """#)
    }

    private func writeLine(_ value: String, in terminal: LocalProcessTerminalView) async throws {
        terminal.send(txt: value + "\n")
        try await waitFor("the child to print fixture-\(value)") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains(
                "fixture-\(value)")
        }
    }

    private func openUnreadTestTab(from window: NSWindow, in app: AppFixture) async throws
        -> TerminalWindowController
    {
        try app.press("t", keyCode: 17, in: window)
        let tab = try #require(app.delegate.controllers.last)
        try await waitFor("the new native tab to become selected") {
            window.tabGroup?.selectedWindow === tab.window && tab.window !== window
        }
        return tab
    }

    private func awaitNewOutput(in window: NSWindow) async throws {
        try await waitFor("the hidden tab to indicate new output") {
            window.tab.accessoryView?.toolTip == "New output"
        }
        #expect(window.tab.accessoryView?.accessibilityLabel() == "New output")
    }
}
