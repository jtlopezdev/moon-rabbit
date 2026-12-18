// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing
import UserNotifications

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func replacingTheJobForOneQuestionKeepsItsAlertUntilTheCurrentPoll() async throws {
        let sessions = CompositionSessions()
        let feedback = AttentionFeedback(AppFixture(shellFixture(""), makeSession: sessions.make))
        defer { feedback.close() }
        let session = try #require(sessions.created.first)
        let reports = try questionReports()
        session.publish(reports.first)
        let badge = try #require(feedback.badge)
        feedback.expectBadge("Needs Input", dock: "1")
        let first = try await feedback.alert(at: 0, titled: "Needs Input")
        await feedback.expectStable("Needs Input", dock: "1", posted: [first])

        for report in reports.refreshes {
            session.publish(report)
            #expect(feedback.badge === badge)
            await feedback.expectStable("Needs Input", dock: "1", posted: [first])
            #expect(feedback.badge === badge)
        }
        session.publish(reports.cleared)
        await feedback.expectStable(nil, dock: nil, posted: [first], removed: [first])
        session.publish(reports.rearmed)
        feedback.expectBadge("Needs Input", dock: "1")
        let next = try await feedback.alert(at: 1, titled: "Needs Input")
        #expect(next != first)
        await feedback.expectStable(
            "Needs Input", dock: "1", posted: [first, next], removed: [first])
    }

    private func questionReports() throws -> (
        first: ProgramAttentionState, refreshes: [ProgramAttentionState],
        cleared: ProgramAttentionState, rearmed: ProgramAttentionState
    ) {
        let old = TerminalForegroundJob(shellPID: 100, shellGroup: 100, group: 200)
        let new = TerminalForegroundJob(shellPID: 100, shellGroup: 100, group: 300)
        let question = ProgramStatus(id: "question", state: .blocked, isAcknowledged: false)
        let first = ProgramAttentionState().receivingStatus(question, foregroundJob: old)
        let duplicate = first.receivingStatus(question, foregroundJob: old)
        let replacement = duplicate.receivingStatus(question, foregroundJob: new)
        let original = try #require(first.jobs[old])
        let stale = try #require(duplicate.jobs[old])
        let current = try #require(replacement.jobs[new])
        #expect(duplicate.clearingStatusReports(revisions: original) == duplicate)
        #expect(replacement.jobs == [new: current])
        let late = replacement.clearingStatusReports(revisions: stale)
        #expect(late == replacement)
        let cleared = late.clearingStatusReports(revisions: current)
        #expect(cleared.statuses.isEmpty && cleared.jobs.isEmpty)
        let rearmed = cleared.receivingStatus(question, foregroundJob: old)
        for revisions in [original, stale, current] {
            #expect(rearmed.clearingStatusReports(revisions: revisions) == rearmed)
        }
        for state in [first, duplicate, replacement, late, rearmed] {
            #expect(state.statuses == [question])
        }
        return (first, [duplicate, replacement, late], cleared, rearmed)
    }

    @Test
    func aMaskedResultCanRearmBetweenDisplayUpdates() async throws {
        let session = CompositionSession(frame: TerminalWindow.defaultContentRect)
        let feedback = AttentionFeedback(AppFixture(shellFixture("")) { _ in session })
        defer { feedback.close() }
        let child = ProgramStatus(id: "question", state: .blocked, isAcknowledged: false)
        let done = ProgramStatus(id: "", state: .done, isAcknowledged: false)
        let blocked = ProgramAttentionState().receivingStatus(child)
        session.publish(blocked)
        let input = try await feedback.alert(at: 0, titled: "Needs Input")
        let ready = blocked.receivingStatus(done)
        session.publish(ready)
        feedback.expectBadge("Needs Input", dock: "1")
        let old = try await feedback.alert(at: 1, titled: "Result Ready")
        let duplicate = ready.receivingStatus(done)
        session.publish(duplicate)
        await feedback.expectStable("Needs Input", dock: "1", posted: [input, old])

        // The UI sees the next completion without an intervening frame for the acknowledgement.
        let acknowledged = try #require(duplicate.acknowledgingResult())
        session.latestProgramStatuses = acknowledged.statuses
        let rearmed = acknowledged.receivingStatus(done)
        session.publish(rearmed)
        try #require(feedback.probe.removed == [old])
        let all = [input, old, try await feedback.alert(at: 2, titled: "Result Ready")]
        #expect(Set(all).count == 3)
        await feedback.expectStable("Needs Input", dock: "1", posted: all, removed: [old])
        session.publish(rearmed.clearingStatus(id: child.id))
        await feedback.expectStable("Result Ready", dock: nil, posted: all, removed: [old, input])
    }

    @Test
    func replacingAttentionCancelsSuspendedAlerts() async throws {
        let session = CompositionSession(frame: TerminalWindow.defaultContentRect)
        let feedback = AttentionFeedback(AppFixture(shellFixture("")) { _ in session })
        let checks = feedback.probe.authorizations
        defer {
            checks.releaseAll()
            feedback.close()
        }
        checks.isHolding = true
        let child = ProgramStatus(id: "question", state: .blocked, isAcknowledged: false)
        let done = ProgramStatus(id: "", state: .done, isAcknowledged: false)
        let both = ProgramAttentionState().receivingStatus(child).receivingStatus(done)
        session.publish(both)
        try await waitFor("both authorization checks") { checks.count == 2 }

        // One refresh clears the question and replaces the result with a new episode.
        let acknowledged = try #require(both.acknowledgingResult())
        session.latestProgramStatuses = acknowledged.statuses
        let next = acknowledged.receivingStatus(done)
        session.latestProgramStatuses = next.statuses
        #expect(feedback.probe.removed.isEmpty)
        session.publish(next.clearingStatus(id: child.id))
        let removed = feedback.probe.removed
        #expect(removed.count == 2 && Set(removed).count == 2)
        #expect(feedback.probe.postAttempts == 0)
        checks.releaseAll()
        try await expectOnlyTheNewResult(in: feedback, removed: removed)
    }

    private func expectOnlyTheNewResult(in feedback: AttentionFeedback, removed: [String])
        async throws
    {
        let probe = feedback.probe
        try await waitFor("both checks to resume") { probe.authorizations.resumed == 2 }
        let last = try await feedback.alert(at: 0, titled: "Result Ready")
        await drainTerminalCallbacks()
        // Rechecking the current episodes alone could also prevent both obsolete posts.
        #expect(probe.authorizations.cancelled == 2)
        #expect(probe.authorizationChecks == 3 && probe.postAttempts == 1)
        #expect(probe.posted.map(\.identifier) == [last] && !removed.contains(last))
        #expect(probe.removed == removed)
        feedback.expectBadge("Result Ready", dock: nil)
    }

    @Test
    func identicalResultsSeparatedByRepeatedInputHaveDistinctAlerts() async throws {
        let feedback = AttentionFeedback(AppFixture(repeatedResultShell))
        defer { feedback.close() }
        let controller = try #require(feedback.app.delegate.controllers.first)
        let terminal = controller.terminal
        terminal.send(txt: "start\n")
        let first = try await feedback.alert(at: 0, titled: "Result Ready")
        #expect(terminal.sessionStatuses.first?.hasReadyResult == true)
        await feedback.expectStable("Result Ready", dock: nil, posted: [first])

        for _ in 0..<2 {
            try feedback.app.type("x", keyCode: 7, in: terminal)
            #expect(terminal.sessionStatuses.first?.isAcknowledged == true)
            try await waitFor("withdrawal of the acknowledged result") {
                !feedback.probe.removed.isEmpty
            }
            await feedback.expectStable(nil, dock: nil, posted: [first], removed: [first])
        }
        try feedback.app.type("\r", keyCode: 36, in: terminal)
        try await ProgramBadgeFixture.awaitLine("xx", in: terminal)
        let next = try await feedback.alert(at: 1, titled: "Result Ready")
        #expect(terminal.sessionStatuses.first?.hasReadyResult == true)
        #expect(next != first)
        await feedback.expectStable(
            "Result Ready", dock: nil, posted: [first, next], removed: [first])
    }

    private var repeatedResultShell: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo || exit 1
            while IFS= read -r line; do
                printf '\rfixture=<%s>\n' "$line"
                printf '\033]7501;app=fixture:state=done\007'
            done
            """#)
    }
}

extension CompositionSession {
    // A redundant refresh must also be harmless when a stale poll changes nothing.
    fileprivate func publish(_ state: ProgramAttentionState) {
        latestProgramStatuses = state.statuses
        onEvent?(.programStatusesChanged)
    }
}

@MainActor
struct AttentionFeedback {
    let app: AppFixture
    let probe = NotificationProbe()
    private let previousDockLabel: String?
    private var controller: TerminalWindowController? { app.delegate.controllers.first }
    var badge: NSView? { controller?.window?.tab.accessoryView }

    init(_ app: AppFixture) {
        self.app = app
        previousDockLabel = app.application.dockTile.badgeLabel
        probe.install(in: app)
    }

    func close() {
        app.close()
        app.application.dockTile.badgeLabel = previousDockLabel
    }

    func alert(at index: Int, titled title: String) async throws -> String {
        try await waitFor("notification for \(title)") { probe.posted.count > index }
        let request = probe.posted[index]
        #expect(request.content.title == title)
        let source = try #require(request.content.userInfo[TerminalNotice.paneKey] as? String)
        #expect(source == controller?.activePane.notificationID.uuidString)
        return request.identifier
    }

    func expectBadge(_ label: String?, dock: String?) {
        #expect((badge == nil) == (label == nil))
        #expect(badge?.accessibilityLabel() == label)
        #expect(controller?.window?.subtitle == (label ?? ""))
        #expect(app.application.dockTile.badgeLabel == dock)
    }

    func expectStable(
        _ label: String?, dock: String?, posted: [String], removed: [String] = []
    ) async {
        func check() {
            expectBadge(label, dock: dock)
            #expect(probe.authorizationChecks == posted.count)
            #expect(probe.postAttempts == posted.count)
            #expect(probe.posted.map(\.identifier) == posted)
            #expect(probe.removed == removed)
        }
        check()
        await drainTerminalCallbacks()
        check()
    }
}
