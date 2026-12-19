// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Testing
import UserNotifications

@testable import MoonRabbit

extension TerminalWindowTests {
    private var waitingStatus: ProgramStatus {
        ProgramStatus(id: "question", state: .blocked, isAcknowledged: false)
    }

    @Test
    func displaysShareOneObservationWhileAlertsFollowTheCurrentEpisode() async throws {
        let sessions = CompositionSessions()
        let feedback = AttentionFeedback(AppFixture(shellFixture(""), makeSession: sessions.make))
        defer { feedback.close() }
        let session = try #require(sessions.created.first)
        session.latestProgramStatuses = [waitingStatus]
        session.onEvent?(.programStatusesChanged)
        let first = try await feedback.alert(at: 0, titled: "Needs Input")
        let picker = try await feedback.openPicker()
        defer { picker.dismiss() }

        session.statusesAfterNextRead = []
        session.onEvent?(.programStatusesChanged)
        #expect(feedback.probe.removed == [first])
        try picker.expectStatus("Needs Input")
        await feedback.expectStable("Needs Input", dock: "1", posted: [first], removed: [first])
        try picker.expectStatus("Needs Input")

        session.onEvent?(.programStatusesChanged)
        try picker.expectStatus(nil)
        await feedback.expectStable(nil, dock: nil, posted: [first], removed: [first])
        try picker.expectStatus(nil)
        try await expectNewQuestion(in: session, feedback: feedback, picker: picker, first: first)
    }

    private func expectNewQuestion(
        in session: CompositionSession, feedback: AttentionFeedback, picker: PanePickerControls,
        first: String
    ) async throws {
        session.statusesAfterNextRead = [waitingStatus]
        session.onEvent?(.programStatusesChanged)
        feedback.expectBadge(nil, dock: nil)
        try picker.expectStatus(nil)
        let next = try await feedback.alert(at: 1, titled: "Needs Input")
        #expect(next != first)
        await feedback.expectStable(nil, dock: nil, posted: [first, next], removed: [first])
        try picker.expectStatus(nil)

        session.onEvent?(.programStatusesChanged)
        try picker.expectStatus("Needs Input")
        await feedback.expectStable(
            "Needs Input", dock: "1", posted: [first, next], removed: [first])
        try picker.expectStatus("Needs Input")
    }

    @Test
    func onlyTheReportingPaneSuppliesTheCapturedIndicator() async throws {
        let sessions = CompositionSessions()
        let feedback = AttentionFeedback(AppFixture(shellFixture(""), makeSession: sessions.make))
        defer { feedback.close() }
        feedback.probe.active = true
        let controller = try #require(feedback.app.delegate.controllers.first)
        controller.split(.right, plan: shellFixture(""), make: sessions.make)
        try #require(sessions.created.count == 2)
        let left = sessions.created[0]
        let right = sessions.created[1]
        let picker = try await feedback.openPicker()
        defer { picker.dismiss() }
        right.latestProgramStatuses = [waitingStatus]
        right.statusesAfterNextRead = []
        right.onEvent?(.programStatusesChanged)
        feedback.expectBadge("Needs Input · Right pane", dock: "1")
        try picker.expectStatus("Needs Input", at: "Right pane")
        try picker.expectStatus(nil, at: "Left pane")

        left.latestProgramStatuses = [waitingStatus]
        right.onEvent?(.programStatusesChanged)
        feedback.expectBadge("Needs Input · Left pane", dock: "1")
        try picker.expectStatus(nil, at: "Right pane")
        try picker.expectStatus("Needs Input", at: "Left pane")
        try await checkExitAndClose(
            in: controller, sessions: sessions, picker: picker, feedback: feedback)
    }

    private func checkExitAndClose(
        in controller: TerminalWindowController, sessions: CompositionSessions,
        picker: PanePickerControls, feedback: AttentionFeedback
    ) async throws {
        sessions.created[0].latestProgramStatuses = []
        let right = sessions.created[1]
        let result = ProgramStatus(id: "", state: .done, isAcknowledged: false)
        right.latestProgramStatuses = [waitingStatus, result]
        right.statusesAfterNextRead = []
        right.exit(0)
        feedback.expectBadge("Result Ready", dock: nil)
        try picker.expectStatus("Result Ready", at: "Right pane")
        try picker.expectStatus(nil, at: "Left pane")
        await feedback.expectStable("Result Ready", dock: nil, posted: [])
        try picker.expectStatus("Result Ready", at: "Right pane")
        controller.closeSession()
        #expect(picker.table.numberOfRows == 0)
        await feedback.expectStable(nil, dock: nil, posted: [])
        #expect(picker.table.numberOfRows == 0)
    }

    @Test
    func filteredPickerAnnouncesOnlyTheClearAndKeepsANestedUpdate() async throws {
        let sessions = CompositionSessions()
        let feedback = AttentionFeedback(AppFixture(shellFixture(""), makeSession: sessions.make))
        defer { feedback.close() }
        feedback.probe.active = true
        let session = try #require(sessions.created.first)
        let recorder = AnnouncementRecorder()
        feedback.app.delegate.panePicker = pickerRestoringQuestion(in: session, recorder: recorder)
        session.latestProgramStatuses = [waitingStatus]
        let picker = try await feedback.openPicker()
        defer { picker.dismiss() }
        picker.enterQuery("Needs Input")
        session.statusesAfterNextRead = []
        session.onEvent?(.programStatusesChanged)
        try #require(recorder.requestCount == 0 && picker.table.numberOfRows == 1)
        session.onEvent?(.programStatusesChanged)
        recorder.expectMessages(["No matching panes"], in: picker.panel)
        await feedback.expectStable("Needs Input", dock: "1", posted: [])
        try picker.expectStatus("Needs Input")
        recorder.expectMessages(["No matching panes"], in: picker.panel)
        picker.dismiss()
        let host = try AppKitHost(window: picker.panel)
        defer { host.close() }
        try recorder.expectMessages(["No matching panes"], in: host)
    }

    private func pickerRestoringQuestion(
        in session: CompositionSession, recorder: AnnouncementRecorder
    ) -> TerminalPanePicker {
        TerminalPanePicker(
            announce: { [question = waitingStatus] panel, message in
                #expect(message == "No matching panes")
                recorder.record(panel, message)
                guard recorder.requestCount == 1 else { return }
                session.latestProgramStatuses = [question]
                session.onEvent?(.programStatusesChanged)
            }, reveal: { _ in false })
    }

    @Test(arguments: [false, true])
    func rearmedQuestionInvalidatesAnAlertInFlight(posting: Bool) async throws {
        let sessions = CompositionSessions()
        let feedback = AttentionFeedback(AppFixture(shellFixture(""), makeSession: sessions.make))
        let probe = feedback.probe
        let gate = posting ? probe.posts : probe.authorizations
        defer {
            gate.releaseAll()
            feedback.close()
        }
        let session = try #require(sessions.created.first)
        gate.isHolding = true
        session.latestProgramStatuses = [waitingStatus]
        session.onEvent?(.programStatusesChanged)
        try await waitFor("a suspended alert") { gate.count == 1 }
        // The next UI event hasn't arrived. Only a fresh episode check can see the change.
        session.latestProgramStatuses = []
        session.latestProgramStatuses = [waitingStatus]
        let reads = session.attentionSnapshotReads
        gate.releaseAll()
        try await waitFor("the alert to recheck its episode") {
            gate.resumed == 1 && session.attentionSnapshotReads > reads
        }
        await drainTerminalCallbacks()
        #expect(gate.cancelled == 0)
        #expect(probe.postAttempts == (posting ? 1 : 0))
        #expect(probe.posted.count == (posting ? 1 : 0))
        #expect(probe.removed == probe.posted.map(\.identifier))
    }
}

extension AttentionFeedback {
    fileprivate func openPicker() async throws -> PanePickerControls {
        let window = try #require(app.delegate.controllers.first?.window)
        await drainTerminalCallbacks()
        return try await PanePickerControls.open(in: app, from: window)
    }
}

extension PanePickerControls {
    fileprivate func expectStatus(_ label: String?, at position: String? = nil) throws {
        try #require(isVisible)
        try #require(table.numberOfRows == (position == nil ? 1 : 2))
        let rows = try (0..<table.numberOfRows).map { row in
            let cell = try #require(table.view(atColumn: 0, row: row, makeIfNecessary: true))
            return textValues(in: cell)
        }
        let row = try #require(rows.first { text in position.map(text.contains) ?? true })
        #expect(
            row.filter { ["Needs Input", "Result Ready"].contains($0) } == [label].compactMap { $0 }
        )
    }
}
