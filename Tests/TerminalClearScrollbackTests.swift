// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import MoonPrism

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func clearingScrollbackPreservesLiveRowsAndResumesFollowingOutput() async throws {
        let fixture = ClearScrollbackFixture()
        let app = try HostedCommandWindow(fixture.plan, makeSession: startupSession)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: fixture.gate)
        }
        let sibling = app.controller.prism.smokeSession
        try app.split(.right)
        let session = app.controller.prism.smokeSession
        try await eventually(
            [session, sibling].allSatisfy { $0.terminal.string.contains("live-tail") })
        let live = session.terminal.string
        try await findMarker("archive-marker", in: session.terminal)
        try #require(session.isScrolledBack)
        let item = try app.item("Clear Scrollback", in: "Edit")
        #expect(item.keyEquivalent == "k" && item.keyEquivalentModifierMask == .command)
        try app.prepared.menuItem(item, in: app.root, target: app.delegate).activate {
            !session.hasScrollableHistory
        }
        try await expectClearedHistory(in: session, live: live)
        #expect(sibling.machine.export().contains("archive-marker"))
        #expect(session.isRunning && app.window.firstResponder === session.terminal)

        try Data().write(to: fixture.gate)
        try await session.terminal.waitForText(
            "new-live-tail", for: "output after clearing history")
    }

    @Test
    func clearScrollbackRechecksBothMenuAndSessionOnTheAlternateScreen() async throws {
        let fixture = ClearScrollbackFixture()
        let app = try HostedCommandWindow(fixture.plan, makeSession: startupSession)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: fixture.gate)
        }
        let session = app.controller.prism.smokeSession
        let normal = try await openAlternateScreen(in: app, gate: fixture.gate)
        let visible = session.scrollbackExportData()
        let item = try app.item("Clear Scrollback", in: "Edit")
        #expect(try !app.prepared.menuItem(item, in: app.root, target: app.delegate).enabled)
        try app.sendStaleAction(item)
        #expect(session.scrollbackExportData() == visible)
        // Inspect the saved page by leaving the alternate screen only on a copy.
        let restored = session.machine.replay([.output(Array("\u{1b}[?1049l".utf8))])
        #expect(Data(restored.state.export().utf8) == normal)
        try await findMarker("alternate marker", in: session.terminal)

        // The child can switch buffers between validation and the session call.
        session.clearScrollback()
        #expect(session.scrollbackExportData() == visible)
        #expect(session.terminal.selectedPlainText == "alternate marker")
        try app.key(.return, in: session.terminal)
        try await eventually(!session.alternate)
        #expect(session.scrollbackExportData() == normal)
    }

    private func openAlternateScreen(in app: HostedCommandWindow, gate: URL) async throws -> Data {
        let session = app.controller.prism.smokeSession
        try await waitFor("the normal history to finish printing") {
            session.terminal.string.contains("live-tail") && session.hasScrollableHistory
        }
        let normal = session.scrollbackExportData()
        try #require(normal.contains(Data("archive-marker".utf8)))
        try #require(try app.command("Clear Scrollback", in: "Edit").enabled)
        // A single gate both releases the child and chooses its next screen.
        try Data("alternate".utf8).write(to: gate, options: .atomic)
        try await session.terminal.waitForText("alternate marker", for: "the alternate screen")
        try #require(app.controller.activePane.session === session)
        try #require(session.alternate && !session.hasScrollableHistory)
        return normal
    }

    @Test
    func clearScrollbackLeavesPanesIntactWhileASheetIsAttached() async throws {
        let fixture = ClearScrollbackFixture()
        let (app, controller, window) = try AppFixture(
            fixture.plan, makeSession: startupSession
        ).openWindow()
        let session = controller.prism.smokeSession
        try await eventually(
            session.terminal.string.contains("live-tail") && session.hasScrollableHistory)
        let item = try clearScrollbackItem(in: app)
        try blockInput(in: window)
        item.menu?.update()
        #expect(!item.isEnabled)
        try app.dispatch(item)
        #expect(session.machine.export().contains("archive-marker"))
    }

    private func findMarker(_ marker: String, in view: PrismTerminalView) async throws {
        try #require(view.findPasteboard.setString(marker, forType: .string))
        view.findAction(.next)
        try await view.waitForFind()
        try #require(view.selectedPlainText == marker)
    }

    private func expectClearedHistory(in session: PrismSession, live: String) async throws {
        let view = session.terminal
        #expect(view.string == live)
        #expect(!session.hasScrollableHistory && !session.isScrolledBack)
        #expect(!session.hasTextSelection)
        #expect(!session.machine.export().contains("archive-marker"))
        #expect(view.accessibilityValue()?.contains("archive-marker") == false)
        view.findAction(.next)
        try await view.waitForFind()
        #expect(!session.hasTextSelection && !session.isScrolledBack)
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
            printf 'live-tail'
            while [ ! -e "$1" ]; do /bin/sleep .02; done
            if [ -s "$1" ]; then
                printf '\033[?1049h\033[Halternate marker'
                IFS= read -r line || exit 1
                printf '\033[?1049l'
            else
                printf '\nnew-live-tail\n'
            fi
            IFS= read -r line
            """#
        return ShellLaunchPlan(
            executable: "/bin/sh",
            arguments: ["-c", script, "clear-scrollback-fixture", gate.path],
            argumentZero: "sh", directory: "/private/tmp")
    }
}

extension TerminalHostedAccessibilityTests {
    @Test
    func scrollbackRetainsEarlierBuildOutputAndEvictsOldLines() async throws {
        let child = shellFixture(
            #"""
            /usr/bin/jot -w 'history-%05d' 25000 1
            printf 'history-ready'
            IFS= read -r line
            """#)
        let app = try HostedCommandWindow(child, makeSession: startupSession).scoped()
        let session = app.controller.prism.smokeSession
        try await session.terminal.waitForText("history-ready", for: "the complete build log")
        // The ready marker occupies the last live row, with no trailing newline.
        let firstRetained = 25_001 - session.machine.rows - 20_000 + 1
        #expect(session.machine.historyCount == 20_000)
        session.scroll(by: .max)
        #expect(session.machine.scrolledBack == 20_000)
        let first = String(format: "history-%05d\n", firstRetained)
        #expect(session.terminal.accessibilityValue()?.hasPrefix(first) == true)
    }
}
