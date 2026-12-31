// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting

@testable import MoonRabbit

@MainActor
@Suite(.serialized, FixtureScope())
struct TerminalHostedAccessibilityTests {
    @Test
    func hostedSwitchAndClosePanes() async throws {
        let fixture = try HostedTerminal().scoped()
        let host = fixture.host
        try await fixture.waitForOutput("latest line")
        try await fixture.submit("left pane", to: fixture.left, expecting: ["left pane"])
        let right = try await fixture.split()
        try await fixture.submit("right pane", to: right, expecting: ["right pane"])
        fixture.expectReplies(["left pane"], in: fixture.left)

        try fixture.switchToLeft()
        try await fixture.submit("back", to: fixture.left, expecting: ["left pane", "back"])
        fixture.expectReplies(["right pane"], in: right)
        try fixture.closeLeftPane(keeping: right)
        try #require(try host.textArea("Terminal").isFocused)
        try #require(try right.element.isFocused)
        try await fixture.submit(
            "surviving pane", to: right, expecting: ["right pane", "surviving pane"])
    }

    @Test
    func hostedFindDismissalRestoresTheOriginalSplitPane() async throws {
        let fixture = try HostedTerminal().scoped()
        let right = try await fixture.split()
        let host = fixture.host
        let field = try fixture.openFind()
        #expect(try fixture.left.element.geometry.frame.maxX < field.geometry.frame.minX)
        try field.typePrintableASCII("zzzz")
        #expect(try host.searchField("Find in Terminal").atLookup.value == "zzzz")
        #expect(try host.staticText("No matches").atLookup.value == "No matches")
        try #require(try field.isFocused)
        try fixture.selectAll(in: field)
        #expect(try field.textSelection.text == "zzzz")
        try host.pressKey(.return)
        #expect(try host.staticText("No matches").atLookup.value == "No matches")
        #expect(try field.textSelection.text == "zzzz")
        try field.typePrintableASCII("oo")
        #expect(try host.searchField("Find in Terminal").atLookup.value == "oo")
        #expect(fixture.find.string(forType: .string) == "oo")
        try fixture.dismissFind()
        try await fixture.submit("after find", to: right, expecting: ["after find"])
        fixture.expectReplies([], in: fixture.left)
        try fixture.switchToLeft()
        try await fixture.submit("left", to: fixture.left, expecting: ["left"])
        fixture.expectReplies(["after find"], in: right)
    }

    @Test(arguments: [true, false])
    func hostedCopyAtTheMargin(literal: Bool) async throws {
        let suffix = literal ? "C A" : #"C界\rA"#
        let setup = #"""
            size=$(/bin/stty size) || exit 1
            width=${size##* }
            printf '%0*d\#(suffix)\n' "$((width - 2))" 0
            """#
        let fixture = try HostedTerminal(setup: setup).scoped()
        let board = privatePasteboard()
        let activity = TerminalCopyActivity(defaults: privateDefaults().defaults, pasteboard: board)
        activity.isPaused = false
        fixture.left.terminal.recordCopy(with: activity)
        try await fixture.waitForOutput(literal ? "C A" : "CA")
        try fixture.copyMargin(literal: literal, board: board)
        #expect(activity.count(.writeAccepted) == (literal ? 1 : 0))
        #expect(activity.count(.emptySelection) == (literal ? 0 : 1))
        #expect(activity.count(.noSelection) == 0 && activity.count(.writeFailed) == 0)
        let after = HostedPasteboardState(board)
        try await fixture.submit("after copy", to: fixture.left, expecting: ["after copy"])
        #expect(HostedPasteboardState(board) == after)
    }

    @Test
    func hostedReturnToLiveAfterDismissingFind() async throws {
        let fixture = try HostedTerminal(
            setup: "printf 'archive marker\\n'; /usr/bin/jot 140; echo live-tail"
        ).scoped()
        try await fixture.waitForOutput("live-tail")
        try fixture.openFind().typePrintableASCII("archive")
        try fixture.dismissFind()
        try await fixture.waitForOutput("archive marker")
        let view = fixture.controller.terminal
        try #require(view.selectedPlainText == "archive")
        fixture.controller.paneCommandSession?.performHistoryAction(.returnToLive)
        try await fixture.waitForOutput("live-tail")
        #expect(view.selectedPlainText == "archive")
        #expect(view.accessibilitySelectedText() == "archive")
        try await fixture.submit("after", to: fixture.left, expecting: ["after"])
    }
}

@MainActor
struct HostedTerminal: TestFixture {
    let application: TerminalApplicationDelegate
    let prepared: PreparedWindow
    var host: AppKitHost { prepared.host }
    let controller: TerminalWindowController
    let window: TerminalWindow
    let left: HostedPane
    let find: NSPasteboard
    private let clipboard = privatePasteboard()
    let plan: ShellLaunchPlan

    init(setup: String = "", sharing delegate: TerminalApplicationDelegate? = nil) throws {
        plan = shellFixture(
            """
            /bin/stty -echo || exit 1
            printf 'latest line\\n'
            \(setup)
            while IFS= read -r command; do printf 'fixture received %s\\n' "$command"; done
            """)
        application =
            delegate
            ?? TerminalApplicationDelegate(
                launchPlan: plan, defaults: AppFixture.isolatedDefaults(),
                makeSession: { PrismSession(frame: $0) })
        controller = application.makeTerminalTab(nil)
        let session = try #require(controller.activePane.session as? PrismSession)
        session.terminal.clipboard = clipboard
        window = try #require(controller.terminalWindow)
        prepared = try PreparedWindow(window)
        application.windowSelection = { [window] in
            TerminalWindowSelection(key: window, main: window, ordered: [])
        }
        left = try Self.mount(session, in: window, host: prepared.host)
        find = .withUniqueName()
        session.terminal.findPasteboard = find
        session.launch(plan)
    }

    private static func mount(_ session: PrismSession, in window: NSWindow, host: AppKitHost) throws
        -> HostedPane
    {
        do {
            let element = try #require(try host.byRole(.textArea, name: "Terminal").all().first)
            // The terminal takes keys but is a read-only NSTextView, so Element.focus() refuses it.
            try #require(window.makeFirstResponder(session.terminal))
            return HostedPane(element: element, terminal: session.terminal)
        } catch {
            host.close()
            window.close()
            throw error
        }
    }

    func close() {
        host.close()
        window.close()
        find.releaseGlobally()
    }

    func split() async throws -> HostedPane {
        controller.split(.right, plan: plan) { frame in
            let session = PrismSession(frame: frame)
            session.terminal.clipboard = clipboard
            session.terminal.findPasteboard = find
            return session
        }
        let panes = try host.byRole(.textArea, name: "Terminal").all()
        try #require(panes.count == 2)
        let terminal = try #require(controller.terminalView as? PrismTerminalView)
        let right = HostedPane(element: panes[1], terminal: terminal)
        try #require(try panes[0].geometry.frame.maxX < right.element.geometry.frame.minX)
        try #require(try right.element.isFocused)
        try await waitFor("right shell") { right.output.contains("latest line") }
        return right
    }

    func copyMargin(literal: Bool, board: NSPasteboard) throws {
        try #require(board.setString("sentinel", forType: .string))
        let before = HostedPasteboardState(board)
        try #require(find.setString(" ", forType: .string))
        try verify(
            "Find Previous", in: "Find",
            shortcut: .init("G", keyCode: 5, modifiers: [.command, .shift])
        ) { left.terminal.selectedRange().length == 1 }
        #expect(HostedPasteboardState(board) == before)
        try #require(try left.element.isFocused)
        #expect(left.terminal.selectedRange().length == 1)
        let selection = try left.element.textSelection
        #expect(selection.range.length == (literal ? 1 : 0))
        #expect(selection.text == (literal ? " " : ""))
        left.terminal.copy(nil)
        #expect(board.changeCount == before.changeCount + (literal ? 1 : 0))
        #expect(board.string(forType: .string) == (literal ? " " : "sentinel"))
    }

    func openFind() throws -> Element {
        try verify("Find…", in: "Find", shortcut: .init("f", keyCode: 3)) {
            try host.searchField("Find in Terminal").isFocused
        }
        let field = try host.searchField("Find in Terminal")
        try #require(try field.isFocused)
        return field
    }

    func dismissFind() throws {
        try host.pressKey(.escape)
        try #require(try host.byRole(.textField, name: "Find in Terminal").all().isEmpty)
    }

    func waitForOutput(_ value: String) async throws {
        try await waitFor(value) { left.output.contains(value) }
    }

    func submit(_ command: String, to pane: HostedPane, expecting replies: [String]) async throws {
        try enter(command, in: pane)
        try await waitFor(command) { pane.output.contains("fixture received " + command) }
        expectReplies(replies, in: pane)
    }

    func expectReplies(_ commands: [String], in pane: HostedPane) {
        let lines = pane.output.components(separatedBy: "\n")
        #expect(
            lines.filter { $0.hasPrefix("fixture received ") }
                == commands.map { "fixture received " + $0 })
    }
}

@MainActor
struct HostedPane {
    let element: Element
    let terminal: PrismTerminalView

    var output: String { terminal.accessibilityValue() ?? "" }
}
