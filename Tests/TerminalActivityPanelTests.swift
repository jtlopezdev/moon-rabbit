// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

@MainActor
struct TerminalActivityReportTests {
    @Test
    func exportHasOnlyOrderedMeasurementsAndRollupsUseNearestRank() throws {
        var events = (1...20).map {
            TerminalRuntimeLog.Event(
                sequence: $0, action: .copy, outcome: .writeAccepted, microseconds: 21 - $0)
        }
        events.append(.init(sequence: 21, action: .readerFind, outcome: .noMatch, microseconds: 75))
        let report = TerminalActivityReport(events: events)
        let rows = report.tsv.components(separatedBy: "\n")
        #expect(rows.count == 22)
        #expect(rows.first == "sequence\taction\toutcome\tduration_us")
        #expect(rows[1] == "1\tcopy\twriteAccepted\t20")
        #expect(rows.last == "21\treaderFind\tnoMatch\t75")
        let summary = report.display.components(separatedBy: "\n")
        #expect(summary[1].split(separator: " ") == ["copy", "20", "10", "19"])
        #expect(summary[2].split(separator: " ") == ["readerFind", "1", "75", "75"])
        #expect(summary[5].split(separator: " ") == ["21", "readerFind", "noMatch", "75"])
        #expect(summary.last?.split(separator: " ") == ["1", "copy", "writeAccepted", "20"])
    }
}

extension TerminalWindowTests {
    @Test
    func engineActivityCopiesOnlyTheOpenedSnapshot() async throws {
        let fixture = try EngineActivityFixture()
        defer { fixture.close() }
        try #require(fixture.board.setString("prior", forType: .string))
        let before = fixture.board.changeCount
        fixture.log.measure(.copy) { ((), .writeAccepted) }
        let snapshot = TerminalActivityReport(events: fixture.log.events)
        let content = try await fixture.open()
        try checkHeading(in: content)
        let text = try #require(firstSubview(NSTextView.self, in: content))
        #expect(!text.isEditable && text.isSelectable)
        #expect(text.accessibilityLabel() == "Engine activity snapshot")
        #expect(text.accessibilityValue() == snapshot.display)
        #expect(fixture.board.changeCount == before)
        fixture.log.measure(.readerCopy) { ((), .noSelection) }
        let button = try accessibleAlertButton("Copy Events", in: content)
        button.performClick(nil)
        #expect(fixture.board.string(forType: .string) == snapshot.tsv)
        #expect(fixture.log.events.count == 2)
        #expect(textValues(in: content).contains("Events copied as tab-separated text."))
        try await fixture.closeSheet(with: "Done", in: content)
    }

    private func checkHeading(in content: NSView) throws {
        func heading(_ view: NSView) -> NSTextField? {
            if let label = view as? NSTextField, label.stringValue == "Engine Activity" {
                return label
            }
            return view.subviews.lazy.compactMap(heading).first
        }
        let label = try #require(heading(content))
        try expectFeedbackContrast(label)
    }

    @Test
    func engineActivityPausesClearsAndResumesWithoutAffectingCopyTotals() async throws {
        let fixture = try EngineActivityFixture()
        defer { fixture.close() }
        let totals = TerminalCopyActivity(defaults: fixture.defaults)
        totals.record(.writeAccepted)
        fixture.log.measure(.readerFind) { ((), .found) }
        try await fixture.closeSheet(with: "Pause Recording", in: fixture.open())
        #expect(totals.isPaused)
        let paused = try await fixture.open()
        let clear = try accessibleAlertButton("Clear Events", in: paused)
        #expect(clear.hasDestructiveAction)
        try await fixture.closeSheet(with: "Clear Events", in: paused)
        #expect(fixture.log.events.isEmpty && fixture.log.isPaused)
        #expect(totals.count(.writeAccepted) == 1)
        let empty = try await fixture.open()
        #expect(textValues(in: empty).contains("No recorded events."))
        #expect(alertButton("Copy Events", in: empty)?.isEnabled == false)
        try await fixture.closeSheet(with: "Resume Recording", in: empty)
        #expect(!totals.isPaused)
    }

    @Test
    func engineActivityAcceptsEscapeAndReturnWithoutChangingStoredEvents() async throws {
        let fixture = try EngineActivityFixture()
        defer { fixture.close() }
        fixture.log.measure(.copy) { ((), .writeFailed) }
        let content = try await fixture.open()
        let sheet = try #require(content.window)
        try fixture.app.sendEscape(to: sheet)
        try await fixture.waitForDismissal()
        let reopened = try await fixture.open()
        let report = try #require(firstSubview(NSTextView.self, in: reopened))
        try #require(reopened.window?.makeFirstResponder(report) == true)
        try fixture.app.type("\r", keyCode: 36, in: report)
        try await fixture.waitForDismissal()
        #expect(fixture.log.events.count == 1 && !fixture.log.isPaused)
    }
}

@MainActor
private struct EngineActivityFixture {
    let suite = UUID().uuidString
    let defaults: UserDefaults
    let log: TerminalRuntimeLog
    let board = NSPasteboard.withUniqueName()
    let panel: TerminalActivityPanel
    let app: AppFixture
    let window: NSWindow

    init() throws {
        defaults = AppFixture.isolatedDefaults(suiteName: suite)
        log = TerminalRuntimeLog(defaults: defaults)
        log.isPaused = false
        panel = TerminalActivityPanel(log: log, pasteboard: board)
        let fixture = AppFixture(shellFixture("IFS= read -r input"))
        do {
            window = try #require(fixture.delegate.controllers.first?.window)
            app = fixture
        } catch {
            fixture.close()
            board.releaseGlobally()
            defaults.removePersistentDomain(forName: suite)
            throw error
        }
    }

    func open() async throws -> NSView {
        panel.present(in: window)
        try await waitFor("the Engine Activity sheet") { window.attachedSheet?.isVisible == true }
        #expect(panel.isPresenting)
        panel.present(in: window)
        let sheet = try #require(window.attachedSheet)
        let content = try #require(sheet.contentView)
        let done = try #require(alertButton("Done", in: content))
        #expect(sheet.defaultButtonCell?.controlView === done)
        return content
    }

    func closeSheet(with title: String, in content: NSView) async throws {
        let button = try #require(alertButton(title, in: content))
        button.performClick(nil)
        try await waitForDismissal()
    }

    func waitForDismissal() async throws {
        try await waitFor("the Engine Activity sheet to close") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
        #expect(!panel.isPresenting)
    }

    func close() {
        if let sheet = window.attachedSheet { window.endSheet(sheet) }
        app.close()
        board.releaseGlobally()
        defaults.removePersistentDomain(forName: suite)
    }
}
