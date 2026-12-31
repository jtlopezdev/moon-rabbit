// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismTerminalView {
    // NSTextView can run a nested event loop and complete the selection
    // before returning. Only the outermost local press owns cancellation.
    func trackSelection(with event: NSEvent) {
        guard selectionDrag == .idle else { return super.mouseDown(with: event) }
        selectionDrag = .tracking
        let center = NotificationCenter.default
        let names = [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification]
        let observers = names.map { name in
            center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.cancelSelectionDrag() }
            }
        }
        defer {
            for observer in observers { center.removeObserver(observer) }
            if selectionDrag == .cancelled { setSelectedRange(NSRange(location: 0, length: 0)) }
            selectionDrag = .idle
        }
        let shown = displayedRevision
        trackEdges(with: event)
        if let shown, displayedRevision == shown, selectionDrag == .tracking {
            finishPromptClick(event)
        }
    }

    // TextKit gets the entire gesture first. Neither a selection nor a
    // modified press may send a cursor movement to a program.
    private func finishPromptClick(_ event: NSEvent) {
        guard event.clickCount == 1, event.type == .leftMouseDown,
            event.modifierFlags.isDisjoint(with: [.command, .option, .shift, .control]),
            selectedRange().length == 0, let window, window.firstResponder === self,
            let session = fileSession, session.isActivePane?() == true
        else { return }
        let down = convert(event.locationInWindow, from: nil)
        let up = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        let cell = gridCellSize
        guard bounds.contains(down), bounds.contains(up),
            Int(down.x / cell.width) == Int(up.x / cell.width),
            Int(down.y / cell.height) == Int(up.y / cell.height)
        else { return }
        let click = PrismInput.promptClick(
            column: Int(down.x / cell.width), row: Int(down.y / cell.height))
        if !session.machine.encode(click).isEmpty { session.send(input: click) }
    }

    func cancelSelectionDrag() {
        edgeDrag = nil
        selectionDrag = selectionDrag.invalidated(if: true)
    }

    override func resignFirstResponder() -> Bool {
        liveFind?.cancel()
        cancelSelectionDrag()
        cancelMouse()
        selectedReferenceWatch = nil
        linkPress = nil
        composition.cancel()
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if window !== newWindow {
            liveFind?.cancel()
            cancelSelectionDrag()
            cancelMouse()
            selectedReferenceWatch = nil
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func cancelOperation(_ sender: Any?) {
        guard selectionDrag != .idle else { return super.cancelOperation(sender) }
        cancelSelectionDrag()
    }

    override func setSelectedRanges(
        _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool
    ) {
        install(ranges, affinity: affinity, tracking: stillSelecting, independent: true)
    }

    // Identify only this call. A setter nested inside a notification from
    // AppKit is independent, even if it installs precisely the same range.
    func setPresentedSelection(_ range: NSRange) {
        historySelections = []
        projectSelection(range)
    }

    func projectSelection(_ range: NSRange) {
        projectSelections([NSValue(range: range)])
    }

    func projectSelections(_ ranges: [NSValue]) {
        install(ranges, affinity: .downstream, tracking: false, independent: false)
    }

    private func install(
        _ ranges: [NSValue], affinity: NSSelectionAffinity, tracking: Bool, independent: Bool
    ) {
        // TextKit can move the selection when replacing characters. A style
        // update can have its own writer before the revision is published.
        if !restoringSelection {
            if independent {
                historySelections = []
                liveFind?.cancel()
            }
            if let watch = selectedReferenceWatch,
                ranges.count != 1 || ranges.first?.rangeValue != watch.range
            {
                selectedReferenceWatch = nil
            }
        }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: tracking)
    }

    // A second drag can put a range back in TextKit before mouse-up. Keep
    // that provisional range out of reads, accessibility and Services.
    override func selectedRange() -> NSRange {
        selectionDrag == .cancelled ? NSRange(location: 0, length: 0) : super.selectedRange()
    }

    override var selectedRanges: [NSValue] {
        get {
            selectionDrag == .cancelled ? [NSValue(range: selectedRange())] : super.selectedRanges
        }
        set { super.selectedRanges = newValue }
    }

    override func copy(_ sender: Any?) {
        guard selectionDrag != .cancelled else { return }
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

    var hasSelection: Bool {
        guard selectionDrag != .cancelled else { return false }
        return !historySelections.isEmpty || selectedRanges.contains { $0.rangeValue.length > 0 }
    }

    private var canExportSelection: Bool { canCopy() && hasSelection }

    override func validRequestor(
        forSendType sendType: NSPasteboard.PasteboardType?,
        returnType: NSPasteboard.PasteboardType?
    ) -> Any? {
        if sendType != nil, !canExportSelection { return nil }
        if !historySelections.isEmpty, returnType == nil, sendType == .string || sendType == .rtf {
            return self
        }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    private func serviceSelection(_ types: [NSPasteboard.PasteboardType]) -> NSAttributedString? {
        guard canExportSelection else { return nil }
        // Plain Services may read the whole history without constructing
        // font and color attributes for thousands of lines.
        if !historySelections.isEmpty, types == [.string] {
            guard let text = selectedPlainText, !text.isEmpty else { return nil }
            return NSAttributedString(string: text)
        }
        guard let text = selectedPassage, text.length > 0 else { return nil }
        return text
    }

    override func writeSelection(to board: NSPasteboard, types: [NSPasteboard.PasteboardType])
        -> Bool
    {
        guard let text = serviceSelection(types) else { return false }
        let formats = types.compactMap { PrismServiceText(text, type: $0) }
        // Do not replace the board or advertise RTF until the exact
        // representations the caller requested are available.
        guard !formats.isEmpty else { return false }
        board.declareTypes(formats.map(\.type), owner: nil)
        return formats.allSatisfy { $0.write(board) }
    }

    override func writeSelection(to board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool
    {
        guard let text = serviceSelection([type]) else { return false }
        return PrismServiceText(text, type: type)?.write(board) == true
    }
}

/// NSTextView still advertises legacy names to Services. Freeze a
/// representation of the same passage before declaring the available types.
@MainActor
private struct PrismServiceText {
    let type: NSPasteboard.PasteboardType
    let write: (NSPasteboard) -> Bool

    init?(_ text: NSAttributedString, type: NSPasteboard.PasteboardType) {
        self.type = type
        switch type {
        case .string, NSPasteboard.PasteboardType("NSStringPboardType"):
            let value = text.string
            write = { $0.setString(value, forType: type) }
        case .rtf, NSPasteboard.PasteboardType("NeXT Rich Text Format v1.0 pasteboard type"):
            guard let data = text.terminalRTF else { return nil }
            write = { $0.setData(data, forType: type) }
        default: return nil
        }
    }
}

extension PrismTerminalView {
    // Read only the chosen spans. The break offsets belong to the same
    // paint as the selected coordinates. Hard returns stay literal.
    func passage(in range: NSRange) -> NSAttributedString? {
        guard let storage = textStorage, range.location >= 0, range.length > 0,
            range.location <= storage.length - range.length
        else { return nil }
        let breaks = rowBreaks.enumerated().compactMap { row, offset in
            NSLocationInRange(offset, range) && joins.indices.contains(row + 1) && joins[row + 1]
                ? offset : nil
        }
        return storage.terminalSpan(range, removing: breaks)
    }

    var selectedPassage: NSAttributedString? {
        let parts =
            historySelections.isEmpty
            ? selectedRanges.compactMap { passage(in: $0.rangeValue) }
            : historySelections.compactMap { historyPassage($0) }
        guard historySelections.isEmpty || parts.count == historySelections.count else {
            return nil
        }
        guard let first = parts.first else { return nil }
        guard parts.count > 1 else { return first }
        let combined = NSMutableAttributedString(attributedString: first)
        for part in parts.dropFirst() {
            combined.append(NSAttributedString(string: "\n"))
            combined.append(part)
        }
        return combined
    }
}
