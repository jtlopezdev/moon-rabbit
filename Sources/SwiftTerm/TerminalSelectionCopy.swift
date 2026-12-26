// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import MoonPrism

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

extension PrismViewCell {
    init(_ cell: LiveCell) {
        let style = cell.style
        let mask = cell.width == 2 ? "  " : " "
        self.init(
            text: style.concealed ? mask : cell.text, width: cell.width,
            foreground: style.foreground.map(PrismViewColor.init),
            background: style.background.map(PrismViewColor.init),
            bold: style.bold, italic: style.italic, underline: style.underline,
            inverse: style.inverse)
    }
}

extension PrismViewColor {
    fileprivate init(_ color: LiveColor) {
        switch color {
        case .indexed(let index): self = .indexed(index)
        case .rgb(let red, let green, let blue): self = .rgb(red, green, blue)
        }
    }
}

extension PrismSession: TerminalReadingSource {
    var selectionIsActive: Bool { hasTextSelection }

    func captureReading(_ scope: TerminalReadingScope, byteLimit: Int) -> TerminalReadingCapture {
        guard !isClosed else { return .unavailable }
        let sample =
            scope == .selection
            ? Reading.capture(terminal.selectedPlainText, byteLimit: byteLimit)
            : machine.captureViewport(byteLimit: byteLimit)
        return sample.terminalCapture
    }
}

extension PrismSession: TerminalEvidenceSource {
    /// Read only the selected span. A painted separator at a soft wrap is
    /// layout, while a hard line break is part of the client's literal text.
    func selectedReference() -> String? {
        let range = terminal.selectedRange()
        guard !isClosed, terminal.selectedRanges.count == 1, (10...128).contains(range.length),
            let text = terminal.textStorage?.mutableString,
            range.location >= 0, range.location <= text.length - range.length
        else { return nil }
        let token = terminal.referenceText(text.substring(with: range), at: range)
        return token.utf8.count <= 128 ? token : nil
    }

    func selectionEvidence() -> TerminalSelectionEvidence? {
        guard selectionIsActive, let revision = terminal.displayedRevision,
            isCurrent(revision)
        else { return nil }
        let ranges = terminal.selectedRanges
        return TerminalSelectionEvidence(
            current: { [weak self] in self?.isCurrent(revision) == true },
            restore: { [weak terminal] in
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
    override func copy(_ sender: Any?) {
        if let copyActivity {
            copyActivity.copySelection(
                from: self, isOpen: canCopy, selection: { selectedPlainText }, write: write)
        } else if canCopy(), let value = selectedPlainText, !value.isEmpty {
            _ = write(value)
        }
    }

    private func write(_ value: String) -> Bool {
        clipboard.clearContents()
        return clipboard.setString(value, forType: .string)
    }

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
        if item.action == #selector(copy(_:)), !canCopy() { return false }
        return super.validateUserInterfaceItem(item)
    }
}
