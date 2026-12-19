// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

private let noMatchingPanes = "No matching panes"

extension TerminalWindowTests {
    @Test
    func panePickerAnnouncesEachFailureOnceWithoutMovingFocus() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let window = try #require(app.delegate.controllers.first?.window)
        let recorder = AnnouncementRecorder()
        var requestsAtReveal: [Int] = []
        app.delegate.panePicker = recordingPicker(recorder) {
            requestsAtReveal.append(recorder.requestCount)
        }
        let picker = try await PanePickerControls.open(in: app, from: window)
        defer { picker.dismiss() }
        try expectEmptyPicker(in: picker, app: app, recorder: recorder)
        picker.enterQuery("")
        #expect(!picker.hasVisibleText(noMatchingPanes) && requestsAtReveal.isEmpty)
        recorder.expectMessages([noMatchingPanes], in: picker.panel)
        let message = "Pane unavailable. Choose another pane."
        // The first reveal must precede the failure announcement. The retry stays silent.
        try expectFailedReveal(message, in: picker, app: app)
        #expect(requestsAtReveal == [1])
        recorder.expectMessages([noMatchingPanes, message], in: picker.panel)
        try expectFailedReveal(message, in: picker, app: app)
        #expect(requestsAtReveal == [1, 2])
        recorder.expectMessages([noMatchingPanes, message], in: picker.panel)
        picker.enterQuery("no fixture match")
        #expect(requestsAtReveal == [1, 2])
        recorder.expectMessages([noMatchingPanes, message, noMatchingPanes], in: picker.panel)
    }

    @Test
    func clearingATitleCannotBrieflyMatchTheOldTitleAndNewFolder() async throws {
        // Only the title event should sample the folder between cd and the picker update.
        let polling = TerminalDirectoryTitlePolling(isUnoccluded: { _ in false })
        let app = AppFixture(directoryTitleFixture, directoryTitlePolling: polling)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let recorder = AnnouncementRecorder()
        app.delegate.panePicker = recordingPicker(recorder) { Issue.record("Unexpected reveal") }
        controller.terminal.send(txt: "title\n")
        try await waitFor("the explicit title") { window.tab.title == "Logs" }
        let picker = try await PanePickerControls.open(in: app, from: window)
        defer { picker.dismiss() }
        picker.enterQuery("Logs var")
        let sent = recorder.snapshot(for: picker.panel)
        try #require(sent.requests.map(\.message) == [noMatchingPanes] && sent.otherCount == 0)

        controller.terminal.send(txt: "var\nclear\n")
        try await waitFor("the new folder title") { window.tab.title == "var" }
        recorder.expectMessages([noMatchingPanes], in: picker.panel)
        #expect(picker.table.numberOfRows == 0 && picker.hasVisibleText(noMatchingPanes))
        #expect(picker.panel.firstResponder === picker.editor)
        controller.terminal.send(txt: "title\n")
        try await waitFor("a real match") { picker.table.numberOfRows == 1 }
        recorder.expectMessages([noMatchingPanes], in: picker.panel)
        controller.terminal.send(txt: "clear\n")
        try await waitFor("the match to disappear") { picker.table.numberOfRows == 0 }
        recorder.expectMessages([noMatchingPanes, noMatchingPanes], in: picker.panel)
    }

    private func recordingPicker(
        _ recorder: AnnouncementRecorder, onReveal: @escaping @MainActor () -> Void
    ) -> TerminalPanePicker {
        TerminalPanePicker(
            announce: { panel, text in
                #expect(panel.firstResponder is NSTextView)
                recorder.record(panel, text)
            },
            reveal: { _ in
                onReveal()
                return false
            })
    }

    private func expectFailedReveal(
        _ message: String, in picker: PanePickerControls, app: AppFixture
    ) throws {
        try picker.enter(in: app)
        #expect(picker.isVisible && picker.hasVisibleText(message))
        #expect(picker.panel.firstResponder === picker.editor)
    }

    private func expectEmptyPicker(
        in picker: PanePickerControls, app: AppFixture, recorder: AnnouncementRecorder
    ) throws {
        picker.enterQuery("no fixture match")
        recorder.expectMessages([noMatchingPanes], in: picker.panel)
        #expect(picker.table.numberOfRows == 0 && picker.hasVisibleText(noMatchingPanes))
        picker.enterQuery("no fixture matches")
        try picker.enter(in: app)
        #expect(picker.isVisible && picker.table.selectedRow == -1)
        #expect(picker.panel.firstResponder === picker.editor)
        #expect(picker.search.currentEditor() === picker.editor)
        recorder.expectMessages([noMatchingPanes], in: picker.panel)
    }

    @Test
    func pickerRowsDistinguishMatchingTitlesWithoutOpeningOnFocus() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let origin = try #require(controller.window)
        let left = controller.terminal
        let right = try app.splitRight(in: controller)
        left.send(txt: "blocked\n")
        try await waitFor("the left pane to need input") { controller.needsInput }
        controller.terminalWindow?.setCustomTabTitle("Review")
        let picker = try await PanePickerControls.open(in: app, from: origin)
        defer { picker.dismiss() }
        try expectSearchGeometry(picker)
        try expectPickerRow(picker, values: ["Review", "Left pane", "Needs Input", "/private/tmp"])
        try picker.key("\u{f701}", code: kVK_DownArrow, in: app)
        try expectPickerRow(picker, values: ["Review", "Right pane", "/private/tmp"])
        picker.enterQuery("Left pane")
        try expectSearchTargets(in: picker.search)
        try expectPickerRow(picker, values: ["Review", "Left pane", "Needs Input", "/private/tmp"])
        #expect(origin.firstResponder === right && controller.terminal === right)
        try picker.key("\u{1B}", code: kVK_Escape, in: app)
        #expect(origin.accessibilityFocusedUIElement as? NSView === right)
        try picker.expectDismissed()
    }

    private func expectSearchGeometry(_ picker: PanePickerControls) throws {
        #expect(picker.panel.contentMinSize.width <= 320)
        picker.panel.setContentSize(NSSize(width: 320, height: 256))
        let content = try #require(picker.panel.contentView)
        content.layoutSubtreeIfNeeded()
        #expect(content.bounds.size == NSSize(width: 320, height: 256))
        #expect(picker.panel.accessibilityTitle() == "Switch Pane")
        let search = try #require(picker.search.cell)
        #expect(search.accessibilityLabel() == "Search panes")
        #expect(picker.search.placeholderString == search.accessibilityLabel())
        #expect(picker.table.accessibilityRole() == .table)
        #expect(picker.table.accessibilityLabel() == "Terminal panes")
        #expect(!picker.search.visibleRect.isEmpty && !picker.table.visibleRect.isEmpty)
        let frame = picker.search.convert(picker.search.bounds, to: content)
        #expect(content.bounds.contains(frame))
    }

    private func expectPickerRow(_ picker: PanePickerControls, values: [String]) throws {
        #expect(picker.panel.firstResponder === picker.editor)
        let row = picker.table.selectedRow
        try #require(row >= 0)
        picker.panel.contentView?.layoutSubtreeIfNeeded()
        // AppKit can return Objective-C row proxies outside the Swift NSAccessibilityRow type.
        let selectedRows = try #require(picker.table.accessibilitySelectedRows() as NSArray?)
        try #require(selectedRows.count == 1)
        let selected = try #require(selectedRows.firstObject)
        let rows = try #require(picker.table.accessibilityRows() as NSArray?)
        #expect(rows.count == picker.table.numberOfRows)
        #expect(rows.index(of: selected) == row)
        let frame = picker.table.rect(ofRow: row)
        #expect(frame.height >= 24 && frame.width >= 24)
        #expect(picker.table.visibleRect.contains(frame))
        try expectRowTarget(row, in: picker.table)
        let cell = try #require(picker.table.view(atColumn: 0, row: row, makeIfNecessary: true))
        #expect(accessibleValues(in: cell) == values)
    }

    private func accessibleValues(in view: NSView) -> [String] {
        if let field = view as? NSTextField, let cell = field.cell,
            cell.accessibilityRole() == .staticText,
            let value = cell.accessibilityValue() as? String
        {
            #expect(!field.isHiddenOrHasHiddenAncestor)
            #expect(!field.visibleRect.isEmpty)
            return [value]
        }
        return view.subviews.flatMap(accessibleValues)
    }
}
