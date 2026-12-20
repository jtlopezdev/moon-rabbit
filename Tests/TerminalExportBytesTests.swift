// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func exportJoinsOnlyScreenEdgeWraps(narrowMargin: Bool) async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        terminal.resize(cols: 8, rows: 2)
        // Both histories end with the same cells and cursor. Only the wrap cause differs.
        let margin = "\u{1B}[1;5HEFGH\u{1B}[?69h\u{1B}[1;4s\u{1B}[HAAAAI"
        let input = narrowMargin ? margin : "AAAAEFGHI"
        terminal.feed(text: "\u{1B}[2J\u{1B}[H\u{1B}[3J" + input + "\u{1B}[?69l\u{1B}[H")
        let snapshot = try #require(terminal.terminalContentSnapshot(region: .all))
        try #require(snapshot.rows.map(\.text) == ["AAAAEFGH", "I"])

        let chooser = try chooseExportDestination(on: terminal, in: app)
        let bytes = try await savedBytes(from: chooser)
        #expect(bytes == Data((narrowMargin ? "AAAAEFGH\nI\n" : "AAAAEFGHI\n").utf8))
    }

    @Test(arguments: [1, 2])
    func exportPreservesBlankRowsWithoutCursorPadding(rows: Int) async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        terminal.resize(cols: 4, rows: rows)
        terminal.feed(text: "\u{1B}[2J\u{1B}[H\u{1B}[3J\u{1B}[\(rows);4H")
        let chooser = try chooseExportDestination(on: terminal, in: app)
        let bytes = try await savedBytes(from: chooser)
        #expect(bytes == (rows == 1 ? Data() : Data([10, 10])))
    }

    @Test
    func exportKeepsPrintedSpacesAndMaskedColumnsAfterExit() async throws {
        let output = "e\u{301}界  \u{1B}[3;3H\u{1B}[8m界x\u{1B}[28mZ "
        let app = AppFixture(shellFixture("printf '\(output)'"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        try await waitFor("the child to exit with its final output") {
            !controller.activePane.session.isRunning
                && terminal.getBufferAsData().contains(Data("界xZ".utf8))
        }
        let rows = terminal.terminalDimensions.rows
        try #require(rows >= 3)
        let chooser = try chooseExportDestination(on: terminal, in: app)
        let bytes = try await savedBytes(from: chooser)
        let expected = "e\u{301}界  \n\n     Z " + String(repeating: "\n", count: rows - 2)
        #expect(bytes == Data(expected.utf8))
    }

    @Test
    func exportRetainsHistoryAndLiveRowsAcrossClear() async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        terminal.resize(cols: 4, rows: 2)
        // Evict the first four characters. The retained prefix still wraps into the live screen.
        terminal.changeScrollback(1)
        terminal.feed(text: "\u{1B}[2J\u{1B}[H\u{1B}[3J12345678X\r\nlast")
        terminal.scroll(toPosition: 0)
        try #require(terminal.visibleRowsText(0..<2) == ["5678", "X"])
        let chooser = try chooseExportDestination(on: terminal, in: app)
        terminal.clearScrollback()
        try #require(!terminal.canScroll)
        let bytes = try await savedBytes(from: chooser)
        #expect(bytes == Data("5678X\nlast\n".utf8))
    }

    private func savedBytes(from chooser: ExportDestinationProbe) async throws -> Data {
        let directory = try makeExportDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        return try await saveExportBytes(chooser, to: directory)
    }
}
