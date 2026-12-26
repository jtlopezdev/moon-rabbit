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
        super.mouseDown(with: event)
    }

    func cancelSelectionDrag() {
        selectionDrag = selectionDrag.invalidated(if: true)
    }

    override func resignFirstResponder() -> Bool {
        liveFind?.cancel()
        cancelSelectionDrag()
        selectedReferenceWatch = nil
        linkPress = nil
        composition.cancel()
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if window !== newWindow {
            liveFind?.cancel()
            cancelSelectionDrag()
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
        // TextKit can replace the selection during presentation. Only an
        // independent change retires Find and any held reference to that span.
        if !restoringSelection && displayedRevision != nil {
            liveFind?.cancel()
            if let watch = selectedReferenceWatch,
                ranges.count != 1 || ranges.first?.rangeValue != watch.range
            {
                selectedReferenceWatch = nil
            }
        }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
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

    private var canExportSelection: Bool {
        canCopy() && selectedRanges.contains { $0.rangeValue.length > 0 }
    }

    override func validRequestor(
        forSendType sendType: NSPasteboard.PasteboardType?,
        returnType: NSPasteboard.PasteboardType?
    ) -> Any? {
        if sendType != nil, !canExportSelection { return nil }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    override func writeSelection(to board: NSPasteboard, types: [NSPasteboard.PasteboardType])
        -> Bool
    {
        canExportSelection && super.writeSelection(to: board, types: types)
    }

    override func writeSelection(to board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool
    {
        canExportSelection && super.writeSelection(to: board, type: type)
    }
}
