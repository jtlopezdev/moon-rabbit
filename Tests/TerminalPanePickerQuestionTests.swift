// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func panePickerKeepsQuestionsWithTheirPanesThroughRedrawAndClear() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let origin = try #require(controller.window)
        let left = controller.terminal
        let right = try app.splitRight(in: controller)
        try await requestQuestions(in: controller, left: left, right: right)
        let picker = try await PanePickerControls.open(in: app, from: origin)
        defer { picker.dismiss() }
        let replacement = "Remove the field next release?"
        try await verifyQuestionReplacement(
            replacement, in: picker, left: left, controller: controller)
        try await redrawQuestion(in: right)
        left.send(txt: "dismiss-question\n")
        try await waitFor("the cleared question to disappear from the selected row") {
            (try? picker.selectedText().contains(replacement)) == false
        }
        #expect(controller.terminalPanes.map(\.needsInput) == [false, true])
        try verifyRemainingQuestion(in: picker, app: app)
        try picker.enter(in: app)
        #expect(origin.firstResponder === right)
        #expect(controller.needsInput)
    }

    @Test(arguments: [0, 5])
    func panePickerKeepsTheQuestionReadableWhenTheAgentClearsItsRequest(selectionLength: Int)
        async throws
    {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let question = "Which compatibility window should we announce?"
        var announcements: [String] = []
        let (picker, terminal) = try await openFilteredQuestionPicker(question, in: app) {
            _, text in
            announcements.append(text)
        }
        defer { picker.dismiss() }
        let selection = NSRange(location: 6, length: selectionLength)
        picker.editor.setSelectedRange(selection)
        let reader = try picker.readQuestion()
        try #require(reader.string == question && !reader.isEditable)

        terminal.send(txt: "dismiss-question\n")
        try await waitFor("the waiting pane to leave the filtered list") {
            picker.table.numberOfRows == 0
        }
        #expect(picker.panel.firstResponder === reader && reader.string == question)
        #expect(announcements.isEmpty, "The empty list must stay quiet while the reader has focus")
        try app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: reader)
        #expect(picker.hasVisibleText("No matching panes"))
        #expect(announcements == ["No matching panes"])
        #expect(try !picker.questionButton().isEnabled)
        try verifyResumedSearch(in: picker, selection: selection, app: app)
        #expect(announcements == ["No matching panes"], "Editing an empty list must stay quiet")
    }

    private func verifyResumedSearch(
        in picker: PanePickerControls, selection: NSRange, app: AppFixture
    )
        throws
    {
        #expect(picker.panel.firstResponder === picker.editor)
        #expect(picker.editor.selectedRange() == selection)
        try app.type("x", keyCode: UInt16(kVK_ANSI_X), in: picker.editor)
        #expect(picker.search.stringValue == (selection.length == 0 ? "needs xinput" : "needs x"))
    }

    private func openFilteredQuestionPicker(
        _ question: String, in app: AppFixture,
        announce: @escaping @MainActor (NSWindow, String) -> Void
    ) async throws -> (PanePickerControls, LocalProcessTerminalView) {
        app.delegate.panePicker = TerminalPanePicker(announce: announce) { _ in false }
        let controller = try #require(app.delegate.controllers.first)
        let origin = try #require(controller.window)
        controller.terminal.send(txt: questionCommand(question))
        try await waitFor("the question to be reported") { controller.needsInput }
        let picker = try await PanePickerControls.open(in: app, from: origin)
        picker.enterQuery("needs input")
        return (picker, controller.terminal)
    }

    @Test
    func projectsThePickersQuestionAndIndicatorFromOneAttentionSnapshot() {
        let session = CompositionSession(frame: .zero)
        session.launch(ProgramBadgeFixture.shell)
        session.latestProgramStatuses = [
            ProgramStatus(id: "", state: .done, isAcknowledged: false),
            ProgramStatus(
                id: "worker", state: .blocked, isAcknowledged: false, question: "Deploy?"),
        ]
        let pane = TerminalPane(session: session)
        let waiting = pane.pickerAttention
        #expect(waiting.status == .needsInput && waiting.question == "Deploy?")
        #expect(session.attentionSnapshotReads == 1)

        session.exit(0)
        let exited = pane.pickerAttention
        #expect(exited.status == .resultReady && exited.question == nil)
        #expect(session.attentionSnapshotReads == 2)

        _ = pane.close()
        let closed = pane.pickerAttention
        #expect(closed.status == nil && closed.question == nil)
    }

    private func requestQuestions(
        in controller: TerminalWindowController, left: LocalProcessTerminalView,
        right: LocalProcessTerminalView
    ) async throws {
        left.send(txt: questionCommand("Keep the old API field?"))
        right.send(txt: questionCommand("Which test fixture should we use?"))
        try await waitFor("both panes to request input") {
            controller.terminalPanes.allSatisfy(\.needsInput)
        }
    }

    private func verifyQuestionReplacement(
        _ replacement: String, in picker: PanePickerControls, left: LocalProcessTerminalView,
        controller: TerminalWindowController
    ) async throws {
        let first = try picker.selectedText()
        #expect(["Left pane", "Keep the old API field?"].allSatisfy(first.contains))
        let episodes = controller.terminalPanes.map(\.attentionEpisodes)
        left.send(txt: questionCommand(replacement))
        try await waitFor("the same report ID to update the selected row while both panes wait") {
            (try? picker.selectedText().contains(replacement)) == true
        }
        let updated = try picker.selectedText()
        #expect(updated.contains("Left pane"))
        #expect(!updated.contains("Keep the old API field?"))
        #expect(controller.terminalPanes.map(\.attentionEpisodes) == episodes)
    }

    private func redrawQuestion(in terminal: LocalProcessTerminalView) async throws {
        terminal.send(txt: "redraw-question\n")
        try await waitFor("the terminal to redraw its alternate screen") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains(
                "question screen redrawn")
        }
    }

    private func verifyRemainingQuestion(in picker: PanePickerControls, app: AppFixture) throws {
        let left = try picker.selectedText()
        #expect(left.contains("Left pane"))
        try picker.key("\u{f700}", code: kVK_UpArrow, in: app)
        let right = try picker.selectedText()
        #expect(
            ["Right pane", "Needs Input", "Which test fixture should we use?"].allSatisfy(
                right.contains))
    }

    private func questionCommand(_ text: String) -> String {
        "question-" + Data(text.utf8).base64EncodedString() + "\n"
    }
}

extension PanePickerControls {
    func questionButton() throws -> NSButton {
        let list = try #require(
            panel.contentView?.subviews.compactMap { $0 as? TerminalPanePickerList }.first)
        return list.questionButton
    }

    func readQuestion() throws -> NSTextView {
        let button = try questionButton()
        try #require(button.isEnabled)
        button.performClick(nil)
        let reader = try #require(panel.firstResponder as? NSTextView)
        try #require(reader !== editor && button.isHiddenOrHasHiddenAncestor)
        return reader
    }
}
