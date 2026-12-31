// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func exportRetryPreservesTheSnapshotEvenAfterMoreOutput() async throws {
        let directory = try makeExportDirectory()
        let app = AppFixture(scrollbackExportShell)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let (controller, window) = try app.firstWindow()
        let terminal = controller.terminal
        terminal.send(txt: "history\n")
        try await terminal.waitForTranscript("snapshot-ready")
        let snapshot = controller.activePane.session.scrollbackExportData()
        let chooser = try app.chooseExportDestination(on: terminal)
        let failed = directory.appending(path: "removed/notes.txt")
        try chooser.select(failed)
        let retry = try await window.exportRecoveryButton(retry: true, for: failed)
        terminal.send(txt: "late\n")
        try await terminal.waitForTranscript("late-output-marker")
        try #require(controller.activePane.session.scrollbackExportData() != snapshot)
        #expect(chooser.proposals == [nil])
        retry.performClick(nil)
        try await window.expectRetriedExport(chooser, previous: failed, snapshot: snapshot)
    }

    @Test(arguments: [false, true])
    func failedExportOffersThePreviousNameAndFolderWithoutSavingAgain(retry: Bool) async throws {
        let directory = try makeExportDirectory()
        let app = AppFixture(.waitingForInput)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let (controller, window) = try app.firstWindow()
        let destination = directory.appending(path: "review log.txt")
        // A directory with the requested filename makes the write fail even for privileged CI.
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        let chooser = try app.chooseExportDestination(on: controller.terminal)
        if retry {
            app.delegate.scrollbackExports.chooseDestination = chooseScrollbackExportDestination
        }
        try chooser.select(destination)
        let button = try await window.exportRecoveryButton(retry: retry, for: destination)
        button.performClick(nil)
        if retry { try await window.cancelProposedExport(to: destination) }
        try await waitFor("the export to return keyboard focus") {
            window.attachedSheet == nil && window.firstResponder === controller.terminal
        }
        await drainTerminalCallbacks()
        #expect(window.attachedSheet == nil && chooser.proposals == [nil])
        try expectUnchangedFolder(at: destination)
        expectCancelledExportIsIdle(app.delegate.scrollbackExports)
    }

    private func expectCancelledExportIsIdle(_ exports: TerminalScrollbackExports) {
        #expect(exports.failedWriteCount == 1)
        #expect(
            !exports.deferQuitIfWriting { _ in Issue.record("A cancelled export deferred quit") })
    }

    private func expectUnchangedFolder(at destination: URL) throws {
        let files = FileManager.default
        let parent = destination.deletingLastPathComponent()
        #expect(try files.contentsOfDirectory(atPath: destination.path).isEmpty)
        #expect(
            try files.contentsOfDirectory(atPath: parent.path) == [destination.lastPathComponent])
    }

    enum ExportScreen {
        case wrapped, blank, history
    }

    // Identical visible cells. A wrap at a narrow margin still needs a newline.
    @Test(arguments: [
        (
            ExportScreen.wrapped, 2,
            "\u{1B}[1;5HEFGH\u{1B}[?69h\u{1B}[1;4s\u{1B}[HAAAAI\u{1B}[?69l\u{1B}[H", "AAAAEFGH\nI\n"
        ),
        (ExportScreen.wrapped, 2, "AAAAEFGHI\u{1B}[?69l\u{1B}[H", "AAAAEFGHI\n"),
        (.blank, 1, "\u{1B}[1;4H", ""), (.blank, 2, "\u{1B}[2;4H", "\n\n"),
        (.history, 2, "12345678X\r\nlast", "5678X\nlast\n"),
    ])
    func exportCapturesScreenBytes(screen: ExportScreen, rows: Int, input: String, expected: String)
        async throws
    {
        let (app, terminal) = try AppFixture(.waitingForInput).openTerminal()
        terminal.resize(cols: screen == .wrapped ? 8 : 4, rows: rows)
        if screen == .history { terminal.changeScrollback(1) }
        terminal.feed(text: "\u{1B}[2J\u{1B}[H\u{1B}[3J" + input)
        if screen == .wrapped {
            let snapshot = try #require(terminal.terminalContentSnapshot(region: .all))
            try #require(snapshot.rows.map(\.text) == ["AAAAEFGH", "I"])
        }
        if screen == .history {
            terminal.scroll(toPosition: 0)
            try #require(terminal.visibleRowsText(0..<2) == ["5678", "X"])
        }
        let chooser = try app.chooseExportDestination(on: terminal)
        if screen == .history {
            terminal.clearScrollback()
            try #require(!terminal.canScroll)
        }
        let bytes = try await savedBytes(from: chooser)
        #expect(bytes == Data(expected.utf8))
    }

    @Test
    func exportKeepsPrintedSpacesAndMaskedColumnsAfterExit() async throws {
        let output = "e\u{301}界  \u{1B}[3;3H\u{1B}[8m界x\u{1B}[28mZ "
        let (app, controller) = try AppFixture(shellFixture("printf '\(output)'")).openController()
        let terminal = controller.terminal
        try await waitFor("the child to exit with its final output") {
            !controller.activePane.session.isRunning
                && terminal.getBufferAsData().contains(Data("界xZ".utf8))
        }
        let rows = terminal.terminalDimensions.rows
        try #require(rows >= 3)
        let chooser = try app.chooseExportDestination(on: terminal)
        let bytes = try await savedBytes(from: chooser)
        let expected = "e\u{301}界  \n\n     Z " + String(repeating: "\n", count: rows - 2)
        #expect(bytes == Data(expected.utf8))
    }

    private func savedBytes(from chooser: ExportDestinationProbe) async throws -> Data {
        let directory = try makeExportDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        return try await saveExportBytes(chooser, to: directory)
    }
}

extension NSWindow {
    fileprivate func expectRetriedExport(
        _ chooser: ExportDestinationProbe, previous: URL, snapshot: Data
    ) async throws {
        try await eventually(attachedSheet == nil && chooser.proposals.count == 2)
        #expect(chooser.window === self && chooser.proposals == [nil, previous])
        let folder = previous.deletingLastPathComponent().deletingLastPathComponent()
        let target = folder.appending(path: "saved.txt")
        try chooser.select(target)
        try await eventually(FileManager.default.fileExists(atPath: target.path))
        #expect(try Data(contentsOf: target) == snapshot)
        #expect(!FileManager.default.fileExists(atPath: previous.path))
    }

    fileprivate func cancelProposedExport(to destination: URL) async throws {
        try await waitFor("the retry save panel") { attachedSheet is NSSavePanel }
        let panel = try #require(attachedSheet as? NSSavePanel)
        defer { panel.cancel(nil) }
        let folder = destination.deletingLastPathComponent().standardizedFileURL
        try await eventually(panel.directoryURL?.standardizedFileURL, equals: folder)
        #expect(panel.nameFieldStringValue == destination.lastPathComponent)
        #expect(panel.allowedContentTypes == [.plainText])
    }

    fileprivate func exportRecoveryButton(retry: Bool, for destination: URL) async throws
        -> NSButton
    {
        try await waitFor("a visible export failure") { attachedSheet?.isVisible == true }
        let sheet = try #require(attachedSheet)
        let content = try #require(sheet.contentView)
        let text = staticTextValues(in: sheet)
        #expect(text.contains("Couldn’t Export Scrollback"))
        #expect(text.contains { $0.contains(destination.lastPathComponent) })
        #expect(text.contains { $0.contains("Try another name or folder.") })
        let save = try accessibleAlertButton("Save As…", in: content)
        let cancel = try accessibleAlertButton("Cancel", in: content)
        #expect(cancel.keyEquivalent == "\u{1b}")
        return retry ? save : cancel
    }
}
