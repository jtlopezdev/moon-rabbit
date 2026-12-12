// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func windowSuppliesTheNotificationSourceEvenWhenTheViewIsDetached() async throws {
        let sessions = CompositionSessions()
        let app = AppFixture(ProgramBadgeFixture.shell, makeSession: sessions.make)
        defer { app.close() }
        let probe = NotificationProbe()
        probe.install(in: app)
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.terminalWindow)
        let session = try #require(sessions.created.first)
        window.setCustomTabTitle("Review")
        session.view.removeFromSuperview()
        try #require(session.view.window == nil)
        session.latestProgramStatuses = [
            ProgramStatus(id: "question", state: .blocked, isAcknowledged: false)
        ]
        session.onEvent?(.programStatusesChanged)
        try await waitFor("the owned pane's notification") { !probe.posted.isEmpty }
        #expect(probe.posted.map(\.content.body) == ["Review"])
    }

    @Test
    func pendingAttentionKeepsItsSourceWhileTheLiveBadgeFollowsTheSplit() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        let probe = NotificationProbe()
        defer {
            probe.authorizations.releaseAll()
            app.close()
        }
        probe.install(in: app)
        probe.authorizations.isHolding = true
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.terminalWindow)
        try await requestInputInBottomPane(in: app, controller: controller, window: window)
        try await waitFor("pending attention") { probe.authorizations.count == 1 }
        #expect(window.subtitle == "Needs Input · Bottom pane")
        probe.authorizations.isHolding = false
        window.setCustomTabTitle("Release")
        try app.pressFocusPaneShortcut(in: window)
        try app.press("w", keyCode: 13, in: window)
        try expectCenteredWindowTitle(
            "Release – Needs Input", in: window, truncating: .byTruncatingHead)
        probe.authorizations.releaseAll()
        try await waitFor("the original request to post") { !probe.posted.isEmpty }
        await drainTerminalCallbacks()
        #expect(probe.authorizationChecks == 1 && probe.removed.isEmpty)
        #expect(probe.posted.map(\.content.body) == ["Review · Bottom pane"])
    }

    private func requestInputInBottomPane(
        in app: AppFixture, controller: TerminalWindowController, window: TerminalWindow
    ) async throws {
        try await ProgramBadgeFixture.writeLine("top-ready", in: controller.terminal)
        window.setCustomTabTitle("Review")
        try app.press("D", keyCode: 2, in: window, modifiers: [.command, .shift])
        controller.terminal.send(txt: "blocked\n")
    }

    @Test
    func waitingBadgeFollowsTheSourceWithoutInterruptingInput() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        let dock = app.application.dockTile
        let previous = dock.badgeLabel
        defer {
            app.close()
            dock.badgeLabel = previous
        }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let left = controller.terminal
        left.send(txt: "blocked\n")
        try await awaitIndicator("Needs Input", in: window)
        let badge = try #require(window.tab.accessoryView as? NSImageView)
        try expectWaitingBadge("Needs Input", count: "1", badge: badge, in: window)
        let right = try app.splitRight(in: controller)
        try expectWaitingBadge("Needs Input · Left pane", count: "1", badge: badge, in: window)
        try await changeWaitingSource(in: app, controller: controller, badge: badge)
        try app.pressFocusPaneShortcut(in: window)
        try #require(window.firstResponder === left)
        try expectWaitingBadge("Needs Input · Right pane", count: "1", badge: badge, in: window)
        try app.press("w", keyCode: 13, in: window)
        try #require(controller.terminalPanes.count == 1 && controller.terminal === right)
        try expectWaitingBadge("Needs Input", count: "1", badge: badge, in: window)
    }

    private func changeWaitingSource(
        in app: AppFixture, controller: TerminalWindowController, badge: NSImageView
    ) async throws {
        let window = try #require(controller.window)
        let left = try #require(controller.terminalPanes.first?.view as? LocalProcessTerminalView)
        let right = controller.terminal
        right.send(txt: "blocked\n")
        try await waitFor("both panes to wait") { app.application.dockTile.badgeLabel == "2" }
        try expectWaitingBadge("Needs Input · Both panes", count: "2", badge: badge, in: window)
        let episodes = controller.terminalPanes.map(\.attentionEpisodes)
        try await ProgramBadgeFixture.writeLine("notice-repeat-both", in: right)
        await drainTerminalCallbacks()
        #expect(controller.terminalPanes.map(\.attentionEpisodes) == episodes)
        try expectWaitingBadge("Needs Input · Both panes", count: "2", badge: badge, in: window)

        try app.type("a", keyCode: 0, in: right)
        left.send(txt: "working\n")
        try await waitFor("only the right pane to wait") {
            app.application.dockTile.badgeLabel == "1"
        }
        try expectWaitingBadge("Needs Input · Right pane", count: "1", badge: badge, in: window)
        #expect(window.accessibilityFocusedUIElement as? NSView === right)
        try app.type("a", keyCode: 0, in: right)
        try app.type("\r", keyCode: 36, in: right)
        try await ProgramBadgeFixture.awaitLine("aa", in: right)
        controller.applyTheme(.mercuryMist)
        try expectWaitingBadge("Needs Input · Right pane", count: "1", badge: badge, in: window)
    }

    private func expectWaitingBadge(
        _ label: String, count: String, badge: NSImageView, in window: NSWindow
    ) throws {
        #expect(window.tab.accessoryView === badge)
        #expect(window.subtitle == label)
        #expect(badge.toolTip == label)
        #expect(badge.accessibilityLabel() == label)
        #expect(badge.image?.accessibilityDescription == label)
        #expect(NSApp.dockTile.badgeLabel == count)
        try expectCenteredWindowTitle(
            "\(window.title) – \(label)", in: window, truncating: .byTruncatingHead)
    }
}
