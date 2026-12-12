// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing
import UserNotifications

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func aBusyMainQueueBoundsCompleteReportsAndPreservesKittyFragments() async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        var reports: [TerminalNotificationMessage] = []
        controller.activePane.session.onNotification = { reports.append($0) }
        let burst = (0..<10).map { "\u{1B}]9;Report \($0)\u{7}" }.joined()
        let fragment = "\u{1B}]99;i=build:d=0;Build\u{7}"
        try feedBeforeMainQueueDrains(burst + fragment, into: controller.terminal)
        #expect(reports.isEmpty)
        await drainTerminalCallbacks()
        #expect(reports.map(\.body) == (0..<8).map { "Report \($0)" })

        reports.removeAll()
        let end = "\u{1B}]99;i=build:p=body;ready\u{7}"
        try feedBeforeMainQueueDrains(end + burst, into: controller.terminal)
        await drainTerminalCallbacks()
        #expect(reports.first?.title == "Build")
        #expect(reports.map(\.body) == ["ready"] + (0..<7).map { "Report \($0)" })
    }

    private func feedBeforeMainQueueDrains(_ text: String, into terminal: LocalProcessTerminalView)
        throws
    {
        // A trailing non-notification on SwiftTerm's serial observer queue fences the burst.
        let fence = DispatchSemaphore(value: 0)
        let token = terminal.observeOscEvents(codes: [777], payloadPrefixLimit: 1) { _ in
            fence.signal()
        }
        defer { token.cancel() }
        terminal.feedSender.feed(text: text + "\u{1B}]777;end\u{7}")
        let reached = fence.wait(timeout: .now() + 5)
        try #require(reached == .success)
    }

    @Test(arguments: [false, true])
    func suspendedReportsKeepTheFirstEightUntilPostingCompletes(reverse: Bool) async throws {
        let burst = NotificationBurst()
        defer { burst.close() }
        let source = try #require(burst.sessions.created.first)
        try burst.send(0..<64, from: source)
        try await burst.expectFull()
        burst.probe.posts.isHolding = true
        burst.probe.authorizations.resumeOne(last: reverse)
        try await waitFor("one suspended system post") { burst.probe.posts.count == 1 }
        try burst.send(64..<66, from: source)
        await drainTerminalCallbacks()
        #expect(burst.probe.authorizationChecks == 8)
        #expect(burst.probe.posted.isEmpty)
        burst.probe.posts.releaseAll()
        try await waitFor("one completed system post") { burst.probe.posted.count == 1 }
        try burst.send(66..<68, from: source)
        try await burst.expectFull()
        try await burst.finishRequests(reverse: reverse)
        #expect(burst.probe.authorizationChecks == 9)
        #expect(burst.probe.postAttempts == 9)
        #expect(Set(burst.probe.posted.map(\.identifier)).count == 9)
        #expect(Set(burst.bodies) == Set((0..<8).map { "Report \($0)" } + ["Report 66"]))
        #expect(burst.probe.removed.isEmpty)
    }

    @Test
    func saturatedPaneLeavesAnotherPaneAndNeedsInputIndependent() async throws {
        let burst = NotificationBurst()
        defer { burst.close() }
        let window = try #require(burst.app.delegate.controllers.first?.window)
        let first = try #require(burst.sessions.created.first)
        try burst.app.press("d", keyCode: 2, in: window)
        let second = try #require(burst.sessions.created.last)
        try #require(first !== second)
        try burst.send(0..<9, from: first)
        try await burst.expectFull()
        burst.probe.authorizations.isHolding = false
        try burst.send(10..<12, from: second)
        first.latestProgramStatuses = [
            ProgramStatus(id: "work", state: .blocked, isAcknowledged: false)
        ]
        first.onEvent?(.programStatusesChanged)
        try await waitFor("two sibling messages and an independent alert") {
            burst.probe.posted.count >= 3
        }
        try burst.send(12..<13, from: first)
        await drainTerminalCallbacks()
        #expect(burst.probe.authorizationChecks == 11 && burst.probe.posted.count == 3)
        #expect(burst.probe.removed.isEmpty)
        #expect(burst.probe.posted.count { $0.content.title == "Needs Input" } == 1)
        #expect(burst.bodies.contains("Report 10") && burst.bodies.contains("Report 11"))
        #expect(burst.probe.authorizations.count == 8)
    }

    @Test
    func closingBeforeAuthorizationCancelsOnlyTheAcceptedReports() async throws {
        let burst = NotificationBurst()
        defer { burst.close() }
        let controller = try #require(burst.app.delegate.controllers.first)
        let source = try #require(burst.sessions.created.first)
        try burst.send(0..<64, from: source)
        #expect(burst.probe.authorizationChecks == 0)
        controller.closeSession()
        let removed = burst.probe.removed
        #expect(removed.count == 8 && Set(removed).count == 8)
        controller.closeSession()
        await drainTerminalCallbacks()
        #expect(burst.probe.removed == removed)
        #expect(burst.probe.authorizationChecks == 0)
    }

    @Test(arguments: [false, true])
    func staleReportsStayBoundedAcrossViewAndClose(closing: Bool) async throws {
        let burst = NotificationBurst()
        defer { burst.close() }
        let controller = try #require(burst.app.delegate.controllers.first)
        let source = try #require(burst.sessions.created.first)
        try burst.send(0..<64, from: source)
        try await burst.expectFull()
        if closing {
            controller.window?.close()
            #expect(burst.probe.removed.count == 8)
        } else {
            burst.viewAndHide()
            try #require(controller.activePane.terminalNotificationToken == nil)
            try burst.send(64..<128, from: source)
            try await burst.expectFull()
        }
        try await burst.releaseAuthorizations()
        #expect(burst.probe.authorizationChecks == 8)
        #expect(burst.probe.postAttempts == 0)
        #expect(burst.probe.authorizations.cancelled == (closing ? 8 : 0))
        if closing { return }
        try burst.send(128..<129, from: source)
        try await waitFor("a fresh report") { !burst.bodies.isEmpty }
        #expect(burst.bodies == ["Report 128"])
    }

    @Test(arguments: [false, true])
    func deniedAndFailedReportsReleaseTheirSlots(denied: Bool) async throws {
        let burst = NotificationBurst()
        defer { burst.close() }
        let source = try #require(burst.sessions.created.first)
        burst.probe.authorization = denied ? .denied : .authorized
        burst.probe.postError = CocoaError(.fileWriteUnknown)
        try burst.send(0..<8, from: source)
        try await burst.expectFull()
        try await burst.releaseAuthorizations()
        #expect(burst.bodies.isEmpty)
        #expect(burst.probe.postAttempts == (denied ? 0 : 8))
        burst.probe.authorization = .authorized
        burst.probe.postError = nil
        try burst.send(8..<16, from: source)
        try await waitFor("all eight slots to become reusable") { burst.bodies.count == 8 }
        #expect(Set(burst.bodies) == Set((8..<16).map { "Report \($0)" }))
    }
}

@MainActor
private struct NotificationBurst {
    let app: AppFixture
    let sessions = CompositionSessions()
    let probe = NotificationProbe()
    var bodies: [String] { probe.posted.map(\.content.body) }

    init() {
        app = AppFixture(shellFixture(""), makeSession: sessions.make)
        probe.authorizations.isHolding = true
        probe.install(in: app)
    }

    func close() {
        probe.authorizations.releaseAll()
        probe.posts.releaseAll()
        app.close()
    }

    func send(_ range: Range<Int>, from session: CompositionSession) throws {
        let notify = try #require(session.onNotification)
        for index in range {
            notify(try #require(TerminalNotificationMessage(title: "", body: "Report \(index)")))
        }
    }

    func expectFull() async throws {
        try await waitFor("eight held authorization checks") { probe.authorizations.count >= 8 }
        await drainTerminalCallbacks()
        try #require(probe.authorizations.count == 8)
    }

    func finishRequests(reverse: Bool) async throws {
        for count in 2...9 {
            probe.authorizations.resumeOne(last: reverse)
            try await waitFor("the next suspended post") { probe.posted.count >= count }
        }
    }

    func releaseAuthorizations() async throws {
        probe.authorizations.releaseAll()
        try await waitFor("all eight checks to resume") { probe.authorizations.resumed == 8 }
        await drainTerminalCallbacks()
    }

    func viewAndHide() {
        probe.active = true
        app.delegate.applicationDidBecomeActive(
            Notification(name: NSApplication.didBecomeActiveNotification))
        probe.active = false
    }
}
