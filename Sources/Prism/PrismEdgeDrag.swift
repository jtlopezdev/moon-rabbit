// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

struct PrismEdgeDrag {
    let origin: NSPoint
    let anchor: PrismPosition
    // TextKit can reinstall a viewport-only selection before the next event.
    // Keep the full passage independently until the gesture ends.
    var passage: PrismHistorySelection?
    var advanced = false
    var advancing = false

    func survives(from old: PrismDocument, to next: PrismDocument) -> Bool {
        guard let passage else { return true }
        return next.rebased(passage, from: old) == passage
    }
}

extension PrismTerminalView {
    // NSTextView owns ordinary selection, including word and block gestures.
    // While its nested loop is tracking, sample a stationary pointer as well.
    func trackEdges(with event: NSEvent) {
        guard event.clickCount == 1, event.type == .leftMouseDown,
            event.modifierFlags.isDisjoint(with: [.option, .command, .control]),
            let session = fileSession, session.hasScrollableHistory, displayedRevision != nil
        else { return super.mouseDown(with: event) }
        edgeDrag = edgeGesture(event, in: session.machine.document)
        guard edgeDrag != nil else { return super.mouseDown(with: event) }
        let timer = Timer(timeInterval: 0.06, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.advanceSelection() }
        }
        RunLoop.main.add(timer, forMode: .eventTracking)
        defer {
            timer.invalidate()
            edgeDrag = nil
        }
        super.mouseDown(with: event)
        // TextKit can install its original viewport range again on release.
        if edgeDrag?.advanced == true, let window {
            extendSelection(to: convert(window.mouseLocationOutsideOfEventStream, from: nil))
        }
    }

    private func edgeGesture(_ event: NSEvent, in document: PrismDocument) -> PrismEdgeDrag? {
        let origin = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: origin)
        guard index != NSNotFound else { return nil }
        let press = position(at: index, in: document)
        guard event.modifierFlags.contains(.shift), hasSelection else {
            return PrismEdgeDrag(origin: origin, anchor: press)
        }
        // Keep the far endpoint of an extended selection. Leave ambiguous
        // presses inside a range and disjoint selections entirely to TextKit.
        guard historySelections.count <= 1, selectedRanges.count == 1 else { return nil }
        let range = selectedRange()
        let selection =
            historySelection
            ?? document.selection(
                from: position(at: range.location, in: document),
                to: position(at: NSMaxRange(range), in: document))
        guard let selection, press <= selection.first || press >= selection.last else { return nil }
        let anchor = press <= selection.first ? selection.last : selection.first
        return PrismEdgeDrag(origin: origin, anchor: anchor, passage: selection)
    }

    func cancelForRepaint() {
        if edgeDrag?.advancing != true { cancelSelectionDrag() }
    }

    // Each tick admits at most one row. No pointer velocity, wall clock
    // or number of coalesced drag events affects the resulting passage.
    func advanceSelection() {
        guard let drag = edgeDrag, !drag.advancing, selectionDrag == .tracking,
            let window, window.firstResponder === self, let session = fileSession,
            !session.isClosed, session.isActivePane?() != false
        else { return }
        let pointer = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard pointer != drag.origin || drag.advanced else { return }
        let movement = edgeMovement(at: pointer.y, in: session.machine)
        if movement != 0 {
            guard advanceHistory(session, by: movement) else { return cancelSelectionDrag() }
            edgeDrag?.advanced = true
        }
        if edgeDrag?.advanced == true { extendSelection(to: pointer) }
    }

    private func edgeMovement(at y: CGFloat, in machine: PrismMachine) -> Int {
        let height = gridCellSize.height
        if y < height && machine.scrolledBack < machine.historyCount { return 1 }
        if y >= CGFloat(machine.rows - 1) * height && machine.scrolledBack > 0 { return -1 }
        return 0
    }

    private func advanceHistory(_ session: PrismSession, by delta: Int) -> Bool {
        let (sample, revision) = session.sampleForFind()
        let shown = session.machine
        guard edgeDrag?.survives(from: shown.document, to: sample.document) == true,
            !sample.document.viewportMoved(from: shown.document),
            sample.sharesViewportRows(0..<shown.rows, with: shown)
        else { return false }
        edgeDrag?.advancing = true
        defer { edgeDrag?.advancing = false }
        return session.commitFind(revision, scroll: delta, retrying: false) == .apply
            && displayedRevision == session.liveRevision
    }

    private func extendSelection(to point: NSPoint) {
        guard let drag = edgeDrag, let session = fileSession else { return }
        let machine = session.machine
        if displayedRevision != session.liveRevision {
            let (sample, _) = session.sampleForFind()
            guard drag.survives(from: machine.document, to: sample.document) else {
                return cancelSelectionDrag()
            }
        }
        let height = gridCellSize.height
        let last = (CGFloat(machine.rows) - 0.5) * height
        let location = NSPoint(
            x: min(bounds.width, max(0, point.x)), y: min(last, max(height / 2, point.y)))
        let index = characterIndexForInsertion(at: location)
        guard index != NSNotFound else { return cancelSelectionDrag() }
        let point = position(at: index, in: machine.document)
        edgeDrag?.passage = machine.document.selection(from: drag.anchor, to: point)
        selectHistory(from: drag.anchor, to: point)
    }
}
