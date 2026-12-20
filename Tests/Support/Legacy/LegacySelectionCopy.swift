// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import MoonPrism
import SwiftTerm

@testable import MoonRabbit

extension SystemAppearanceTerminalView {
    // SwiftTerm validates the active selection without extracting scrollback.
    // Sample once at dispatch. An exited shell can still have an open document.
    func copySelection(recording activity: TerminalCopyActivity, write: (String) -> Bool) {
        activity.copySelection(
            from: self,
            isOpen: {
                guard let session = processDelegate as? SwiftTermSession else { return false }
                return session.terminal === self && !session.isClosed
            }, selection: { getSelection() }, write: write)
    }
}

extension SwiftTermSession: TerminalReadingSource {
    // Menu validation must not extract a potentially large scrollback selection.
    var selectionIsActive: Bool { terminal.selectionActive }

    func captureReading(_ scope: TerminalReadingScope, byteLimit: Int) -> TerminalReadingCapture {
        guard !isClosed, terminal.processDelegate === self else { return .unavailable }
        let capture =
            scope == .selection
            ? Reading.capture(terminal.getSelection(), byteLimit: byteLimit)
            : captureViewport(byteLimit: byteLimit)
        return capture.terminalCapture
    }

    private func captureViewport(byteLimit: Int) -> ReadingCapture {
        // One observation at dispatch. It can lead a synchronized display update.
        guard let snapshot = terminal.terminalContentSnapshot(region: .viewport) else {
            return .unavailable
        }
        let rows = snapshot.rows.lazy.map { row in
            ReadingRow(cells: row.cells.map(ReadingCell.init), continuesPrevious: row.isWrapped)
        }
        return Reading.capture(rows: rows, byteLimit: byteLimit)
    }
}

extension ReadingCell {
    fileprivate init(_ cell: TerminalCellSnapshot) {
        if cell.isBlank {
            self = .blank
        } else if cell.attribute.style.contains(.invisible) {
            self = .concealed(wide: cell.width == 2)
        } else {
            self = .text(cell.text, wide: cell.width == 2)
        }
    }
}
