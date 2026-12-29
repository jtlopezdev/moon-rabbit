// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func titleBurstsCoalesceUntilTheSessionCloses() async throws {
        let session = CompositionSession(frame: .zero)
        var titles: [String] = []
        func record(_ pane: TerminalPane, event: TerminalPaneNotification) {
            guard case .contextChanged = event else { return }
            titles.append(pane.tabTitle(homeDirectory: "/").label)
        }
        let owner = TerminalWindowController(session: session, notify: record)
        let window = try #require(owner.terminalWindow)
        defer { owner.close() }
        session.launch(directoryTitleFixture)
        let before = window.title
        for name in ["First", "Second", "Last"] { session.onEvent?(.titleChanged(name)) }
        #expect(titles == ["First", "Second", "Last"])
        #expect(window.title == before)
        await drainTerminalCallbacks()
        #expect(window.title == "Last")
        #expect(window.tab.attributedTitle?.string == "Last")
        #expect(window.accessibilityTitle() == "Last")
        session.onEvent?(.titleChanged("Next"))
        await drainTerminalCallbacks()
        #expect(window.title == "Next")
        session.onEvent?(.titleChanged("Queued"))
        owner.closeSession()
        await drainTerminalCallbacks()
        #expect(window.title == "Next")
    }

    @Test
    func focusAndExitSupersedePendingTitles() async throws {
        let left = CompositionSession(frame: .zero)
        let right = CompositionSession(frame: .zero)
        let owner = TerminalWindowController(session: left)
        let window = try #require(owner.terminalWindow)
        defer { window.close() }
        left.launch(directoryTitleFixture)
        left.onEvent?(.titleChanged("Left"))
        owner.split(.right, plan: directoryTitleFixture) { _ in right }
        right.onEvent?(.titleChanged("Right"))
        try #require(window.makeFirstResponder(left.view))
        #expect(window.title == "Left")
        await drainTerminalCallbacks()
        #expect(window.title == "Left")
        left.onEvent?(.titleChanged("Before exit"))
        left.exit(7)
        let ended = "Moon Rabbit — Shell exited (status 7)"
        #expect(window.title == ended)
        await drainTerminalCallbacks()
        #expect(window.title == ended)
    }
}
