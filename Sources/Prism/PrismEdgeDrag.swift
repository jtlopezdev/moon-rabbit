// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

struct PrismEdgeDrag {
    let origin: NSPoint
    let anchor: PrismPosition
    var advanced = false
    var advancing = false
}

extension PrismTerminalView {
    // NSTextView owns ordinary selection, including word and block gestures.
    // While its nested loop is tracking, sample a stationary pointer as well.
    func trackEdges(with event: NSEvent) {
        guard event.clickCount == 1, event.type == .leftMouseDown,
            event.modifierFlags.isDisjoint(with: [.option, .command, .control]),
            let session = fileSession, session.hasScrollableHistory, displayedRevision != nil
        else { return super.mouseDown(with: event) }
        let origin = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: origin)
        guard index != NSNotFound else { return super.mouseDown(with: event) }
        let anchor = position(at: index, in: session.machine.document)
        edgeDrag = PrismEdgeDrag(origin: origin, anchor: anchor)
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
        guard !sample.document.viewportMoved(from: shown.document),
            sample.sharesViewportRows(0..<shown.rows, with: shown)
        else { return false }
        edgeDrag?.advancing = true
        defer { edgeDrag?.advancing = false }
        return session.commitFind(revision, scroll: delta, retrying: false) == .apply
            && displayedRevision == session.liveRevision
    }

    private func extendSelection(to point: NSPoint) {
        guard let drag = edgeDrag, let machine = fileSession?.machine else { return }
        let height = gridCellSize.height
        let last = (CGFloat(machine.rows) - 0.5) * height
        let location = NSPoint(
            x: min(bounds.width, max(0, point.x)), y: min(last, max(height / 2, point.y)))
        let index = characterIndexForInsertion(at: location)
        guard index != NSNotFound else { return cancelSelectionDrag() }
        selectHistory(from: drag.anchor, to: position(at: index, in: machine.document))
    }
}
