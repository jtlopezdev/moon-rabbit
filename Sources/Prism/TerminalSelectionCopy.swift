// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import MoonPrism

typealias PrismMachine = LiveSession
typealias PrismSize = LiveSize
typealias PrismEffect = LiveEffect
typealias PrismReport = LiveReport

typealias PrismPosition = LivePosition
typealias PrismHistorySelection = LiveSelection
typealias PrismDocument = LiveDocument
typealias PrismCell = LiveCell
typealias PrismBackgroundRun = LiveBackgroundRun
typealias PrismColor = LiveColor
typealias PrismStyle = LiveStyle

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
        if outcome == .writeFailed {
            NSAlert.explain(
                "Copy Failed", "The clipboard may be empty. Try copying again.", in: window)
        } else {
            NSAlert.explain(
                "Nothing Copied", "The selection has no text to copy. The clipboard is unchanged.",
                in: window)
        }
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

extension PrismSession {
    func captureReading(_ scope: TerminalReadingScope, byteLimit: Int) -> TerminalReadingCapture {
        guard !isClosed else { return .unavailable }
        if scope == .viewport {
            return machine.captureViewport(byteLimit: byteLimit).terminalCapture
        }
        // Painted substitutions occupy exactly one BMP code unit each.
        // Check scalar boundaries without expanding the whole source.
        let text = terminal.string
        guard
            terminal.selectedRanges.allSatisfy({ $0.rangeValue.terminalTextRange(in: text) != nil })
        else { return .partialCharacter }
        return Reading.capture(terminal.selectedPlainText, byteLimit: byteLimit).terminalCapture
    }
}

extension PrismSession {
    /// Read only the selected span. A painted separator at a soft wrap is
    /// layout, while a hard line break is part of the client's literal text.
    func selectedReference() -> String? {
        let range = terminal.selectedRange()
        guard !isClosed, selectionFitsViewport, terminal.selectedRanges.count == 1,
            (10...128).contains(range.length),
            let token = terminal.passage(in: range)?.string
        else { return nil }
        return token.utf8.count <= 128 ? token : nil
    }

    // A clipped token must never authorize an action on a shorter reference.
    private var selectionFitsViewport: Bool {
        guard let selection = terminal.historySelections.first else { return true }
        guard terminal.historySelections.count == 1 else { return false }
        let visible = machine.document.viewport
        return visible.contains(selection.first.row) && visible.contains(selection.last.row)
    }

    func selectionEvidence() -> TerminalSelectionEvidence? {
        guard selectionIsActive, let revision = terminal.displayedRevision,
            isCurrent(revision)
        else { return nil }
        let ranges = terminal.selectedRanges
        let history = terminal.historySelections
        return TerminalSelectionEvidence(
            current: { [weak self] in self?.isCurrent(revision) == true },
            restore: { [weak terminal] in
                if !history.isEmpty {
                    terminal?.selectHistory(history)
                    return terminal?.historySelections == history
                }
                terminal?.selectedRanges = ranges
                return terminal?.selectedRanges == ranges
            })
    }

    // Every presentation (including scroll and resize) and each incoming
    // byte slice advance the same counter. A repaint can reproduce identical
    // text and a newer live document can be waiting for the next draw.
    private func isCurrent(_ revision: UInt64) -> Bool {
        !isClosed && terminal.displayedRevision == revision && liveRevision == revision
    }
}

extension PrismTerminalView {
    private var acceptsTerminalPaste: Bool {
        guard onPaste != nil else { return false }
        guard let window else { return true }
        return window.firstResponder === self && window.attachedSheet == nil
    }

    override func paste(_ sender: Any?) {
        // A lazy pasteboard owner can run AppKit callbacks during a read.
        let source = window
        let board = clipboard
        guard acceptsTerminalPaste, let deliver = preparePaste() else { return }
        let count = board.changeCount
        guard let text = board.string(forType: .string),
            clipboard === board, board.changeCount == count, window === source, acceptsTerminalPaste
        else { return }
        deliver(text)
    }

    private func preparePaste() -> (@MainActor (String) -> Void)? {
        guard let fileSession else { return onPaste }
        return fileSession.preparePaste()
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)) {
            return acceptsTerminalPaste && clipboard.availableType(from: [.string]) != nil
        }
        if item.action == #selector(copy(_:)) {
            guard selectionDrag != .cancelled, canCopy() else { return false }
            if !historySelections.isEmpty { return true }
        }
        return super.validateUserInterfaceItem(item)
    }
}
