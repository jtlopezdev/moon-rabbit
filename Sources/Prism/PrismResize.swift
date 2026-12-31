// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismSize {
    var window: winsize {
        winsize(ws_row: UInt16(rows), ws_col: UInt16(columns), ws_xpixel: 0, ws_ypixel: 0)
    }
}

struct PrismResize {
    let frame: PrismFrame
    let selections: [PrismHistorySelection]
}

extension PrismDocument {
    func carry(_ selections: [PrismHistorySelection], from old: Self) -> [PrismHistorySelection] {
        let carried = selections.compactMap { rebased($0, from: old) }
        return carried.count == selections.count ? carried : []
    }
}

extension PrismState {
    // Output can be ahead of the presented grid. Account for those edits
    // first. Keep the exact resized frame and its ranges together so later
    // PTY reads cannot supply a different document for the same coordinates.
    mutating func resize(
        _ size: PrismSize, from prior: PrismMachine, preserving original: [PrismHistorySelection]
    ) -> PrismResize? {
        var ranges = machine.document.carry(original, from: prior.document)
        guard machine.resize(size, preserving: &ranges) else { return nil }
        return PrismResize(frame: frame(), selections: ranges)
    }
}

extension PrismTerminalView {
    func prepareResize(
        _ result: PrismResize, from prior: PrismMachine, original: [PrismHistorySelection]
    ) {
        cancelSelectionDrag()
        selectedReferenceWatch = nil
        liveFind?.resized(
            from: prior, to: result.frame.machine, before: original, after: result.selections)
        historySelections = result.selections
        if historySelections.isEmpty && hasSelection {
            projectSelection(NSRange(location: 0, length: 0))
        }
    }
}
