// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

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
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        terminal.send(txt: "history\n")
        try await waitForTranscript("snapshot-ready", in: terminal)
        let snapshot = controller.activePane.session.scrollbackExportData()
        let chooser = try chooseExportDestination(on: terminal, in: app)
        let failed = directory.appending(path: "removed/notes.txt")
        try chooser.select(failed)
        let retry = try await exportRecoveryButton(retry: true, for: failed, in: window)
        terminal.send(txt: "late\n")
        try await waitForTranscript("late-output-marker", in: terminal)
        try #require(controller.activePane.session.scrollbackExportData() != snapshot)
        #expect(chooser.proposals == [nil])
        retry.performClick(nil)
        try await expectRetriedExport(chooser, previous: failed, in: window, snapshot: snapshot)
    }

    private func expectRetriedExport(
        _ chooser: ExportDestinationProbe, previous: URL, in window: NSWindow, snapshot: Data
    ) async throws {
        try await waitFor("the choice of a new destination") {
            window.attachedSheet == nil && chooser.proposals.count == 2
        }
        #expect(chooser.window === window && chooser.proposals == [nil, previous])
        let folder = previous.deletingLastPathComponent().deletingLastPathComponent()
        let target = folder.appending(path: "saved.txt")
        try chooser.select(target)
        try await waitFor("the replacement destination to be written") {
            FileManager.default.fileExists(atPath: target.path)
        }
        #expect(try Data(contentsOf: target) == snapshot)
        #expect(!FileManager.default.fileExists(atPath: previous.path))
    }

    @Test(arguments: [false, true])
    func failedExportOffersThePreviousNameAndFolderWithoutSavingAgain(retry: Bool) async throws {
        let directory = try makeExportDirectory()
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer {
            app.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let destination = directory.appending(path: "review log.txt")
        // A directory with the requested filename makes the write fail even for privileged CI.
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        let chooser = try chooseExportDestination(on: controller.terminal, in: app)
        if retry {
            app.delegate.scrollbackExports.chooseDestination = chooseScrollbackExportDestination
        }
        try chooser.select(destination)
        let button = try await exportRecoveryButton(retry: retry, for: destination, in: window)
        button.performClick(nil)
        if retry { try await cancelProposedExport(to: destination, in: window) }
        try await waitFor("the export to return keyboard focus") {
            window.attachedSheet == nil && window.firstResponder === controller.terminal
        }
        await drainTerminalCallbacks()
        #expect(window.attachedSheet == nil && chooser.proposals == [nil])
        try expectUnchangedFolder(at: destination)
        #expect(app.delegate.scrollbackExports.failedWriteCount == 1)
    }

    private func expectUnchangedFolder(at destination: URL) throws {
        let files = FileManager.default
        let parent = destination.deletingLastPathComponent()
        #expect(try files.contentsOfDirectory(atPath: destination.path).isEmpty)
        #expect(
            try files.contentsOfDirectory(atPath: parent.path) == [destination.lastPathComponent])
    }

    private func cancelProposedExport(to destination: URL, in window: NSWindow) async throws {
        try await waitFor("the retry save panel") { window.attachedSheet is NSSavePanel }
        let panel = try #require(window.attachedSheet as? NSSavePanel)
        defer { panel.cancel(nil) }
        #expect(panel.nameFieldStringValue == destination.lastPathComponent)
        #expect(
            panel.directoryURL?.standardizedFileURL
                == destination.deletingLastPathComponent().standardizedFileURL)
        #expect(panel.allowedContentTypes == [.plainText])
    }

    private func exportRecoveryButton(retry: Bool, for destination: URL, in window: NSWindow)
        async throws -> NSButton
    {
        try await waitFor("a visible export failure") { window.attachedSheet != nil }
        let sheet = try #require(window.attachedSheet)
        let content = try #require(sheet.contentView)
        let text = staticTextValues(in: sheet)
        #expect(text.contains("Couldn’t Export Scrollback"))
        #expect(text.contains { $0.contains(destination.lastPathComponent) })
        #expect(text.contains { $0.contains("Try another name or folder.") })
        let save = try #require(alertButton("Save As…", in: content))
        let cancel = try #require(alertButton("Cancel", in: content))
        for button in [save, cancel] {
            #expect(!button.isHiddenOrHasHiddenAncestor && !button.visibleRect.isEmpty)
            #expect(button.isEnabled && button.cell?.accessibilityRole() == .button)
            #expect(button.accessibilityTitle() == button.title)
        }
        #expect(cancel.keyEquivalent == "\u{1b}")
        return retry ? save : cancel
    }

    private func staticTextValues(in parent: any NSAccessibilityProtocol) -> [String] {
        guard let children = parent.accessibilityChildren() else { return [] }
        return children.compactMap { $0 as? any NSAccessibilityProtocol }.flatMap {
            child -> [String] in
            if child.accessibilityRole() == .staticText,
                let text = child.accessibilityValue() as? String
            {
                #expect(!child.accessibilityFrame().isEmpty)
                return [text]
            }
            return staticTextValues(in: child)
        }
    }
}
