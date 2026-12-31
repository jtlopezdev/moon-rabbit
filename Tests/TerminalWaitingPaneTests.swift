// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func windowSuppliesTheNotificationSourceEvenWhenTheViewIsDetached() async throws {
        let sessions = CompositionSessions()
        let app = AppFixture(ProgramBadgeFixture.shell, makeSession: sessions.make).scoped()
        let probe = NotificationProbe(in: app.delegate)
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
        let app = AppFixture(ProgramBadgeFixture.shell).scoped()
        let probe = NotificationProbe(in: app.delegate)
        _ = probe.hold(.authorizing)
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.terminalWindow)
        try await requestInputInBottomPane(in: app, controller: controller, window: window)
        try await waitFor("pending attention") { probe.authorizations.count == 1 }
        #expect(window.subtitle == "Needs Input · Bottom pane")
        probe.authorizations.isHolding = false
        window.setCustomTabTitle("Release")
        try app.press(.focusOtherPane, in: window)
        try app.press(.close, in: window)
        try window.expectCenteredWindowTitle(
            "Release – Needs Input", truncating: .byTruncatingHead)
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
        try app.press(.splitBelow, in: window)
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
        let (controller, window) = try app.firstWindow()
        let left = controller.terminal
        left.send(txt: "blocked\n")
        try await window.awaitIndicator("Needs Input")
        let badge = try #require(window.tab.accessoryView as? NSImageView)
        try window.expectWaitingBadge("Needs Input", count: "1", badge: badge)
        let right = try app.splitRight(in: controller)
        try window.expectWaitingBadge("Needs Input · Left pane", count: "1", badge: badge)
        try await changeWaitingSource(in: app, controller: controller, badge: badge)
        try app.press(.focusOtherPane, in: window)
        try #require(window.firstResponder === left)
        try window.expectWaitingBadge("Needs Input · Right pane", count: "1", badge: badge)
        try app.press(.close, in: window)
        try #require(controller.terminalPanes.count == 1 && controller.terminal === right)
        try window.expectWaitingBadge("Needs Input", count: "1", badge: badge)
    }

    private func changeWaitingSource(
        in app: AppFixture, controller: TerminalWindowController, badge: NSImageView
    ) async throws {
        let window = try #require(controller.window)
        let left = try #require(controller.terminalPanes.first?.view as? LocalProcessTerminalView)
        let right = controller.terminal
        try await right.sendLine("blocked", until: app.application.dockTile.badgeLabel == "2")
        try window.expectWaitingBadge("Needs Input · Both panes", count: "2", badge: badge)
        let episodes = controller.terminalPanes.map(\.attentionEpisodes)
        try await ProgramBadgeFixture.writeLine("notice-repeat-both", in: right)
        await drainTerminalCallbacks()
        #expect(controller.terminalPanes.map(\.attentionEpisodes) == episodes)
        try window.expectWaitingBadge("Needs Input · Both panes", count: "2", badge: badge)

        try app.type("a", keyCode: 0, in: right)
        try await left.sendLine("working", until: app.application.dockTile.badgeLabel == "1")
        try window.expectWaitingBadge("Needs Input · Right pane", count: "1", badge: badge)
        #expect(window.accessibilityFocusedUIElement as? NSView === right)
        try app.type("a", keyCode: 0, in: right)
        try app.type(.enter, in: right)
        try await ProgramBadgeFixture.awaitLine("aa", in: right)
        controller.applyTheme(.mercuryMist)
        try window.expectWaitingBadge("Needs Input · Right pane", count: "1", badge: badge)
    }
}

extension NSWindow {
    fileprivate func expectWaitingBadge(_ label: String, count: String, badge: NSImageView) throws {
        #expect(tab.accessoryView === badge)
        #expect(subtitle == label)
        #expect(badge.toolTip == label)
        #expect(badge.accessibilityLabel() == label)
        #expect(badge.image?.accessibilityDescription == label)
        #expect(NSApp.dockTile.badgeLabel == count)
        try expectCenteredWindowTitle(
            "\(title) – \(label)", truncating: .byTruncatingHead)
    }
}
