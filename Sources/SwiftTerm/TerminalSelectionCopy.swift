// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL || MOON_RABBIT_ACCESSIBILITY_TESTS
    import AppKit
    import MoonPrism
    import SwiftTerm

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

    extension TerminalCopyActivity {
        func copySelection(
            from view: NSView, isOpen: () -> Bool, selection: () -> String?,
            write: (String) -> Bool
        ) {
            let outcome: Outcome? = runtime.measure(
                .copy, count: { record($0 ?? .noSelection) },
                {
                    guard isOpen() else { return (nil, .staleTarget) }
                    return sampleAndWrite(selection(), write: write)
                })
            if let outcome, outcome != .writeAccepted { explainFailedCopy(outcome, in: view) }
        }

        private func sampleAndWrite(_ selection: String?, write: (String) -> Bool)
            -> (Outcome?, TerminalRuntimeLog.Outcome)
        {
            switch Reading.capture(selection, byteLimit: .max) {
            case .retained(let reading):
                return write(reading.text)
                    ? (.writeAccepted, .writeAccepted) : (.writeFailed, .writeFailed)
            case .empty:
                return (.emptySelection, .emptySelection)
            case .unavailable, .exceedsLimit:
                // A Swift string's UTF-8 count fits in Int. No excerpt limit applies to Copy.
                return (.noSelection, .noSelection)
            }
        }

        private func explainFailedCopy(_ outcome: Outcome, in view: NSView) {
            guard let window = view.window, window.isKeyWindow, window.firstResponder === view,
                window.canPresentSheet
            else { return }
            let alert = NSAlert()
            if outcome == .writeFailed {
                alert.messageText = "Copy Failed"
                alert.informativeText = "The clipboard may be empty. Try copying again."
            } else {
                alert.messageText = "Nothing Copied"
                alert.informativeText =
                    "The selection has no text to copy. The clipboard is unchanged."
            }
            alert.addButton(withTitle: "OK")
            alert.beginSheet(for: window, escapeResponse: .alertFirstButtonReturn) { _ in }
        }
    }

    extension SwiftTermSession: TerminalReadingSource {
        // Menu validation must not extract a potentially large scrollback selection.
        var selectionIsActive: Bool { terminal.selectionActive }

        func captureReading(_ scope: TerminalReadingScope, byteLimit: Int) -> TerminalReadingCapture
        {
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

    extension ReadingCapture {
        var terminalCapture: TerminalReadingCapture {
            switch self {
            case .retained(let reading): .retained(reading.text)
            case .unavailable: .unavailable
            case .empty: .empty
            case .exceedsLimit: .exceedsLimit
            }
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
#endif
