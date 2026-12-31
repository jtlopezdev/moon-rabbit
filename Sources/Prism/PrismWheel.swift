// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismTerminalView {
    func wheelSample(_ event: NSEvent, cell: CGSize) -> PrismWheelSample? {
        // Record point and line deltas at the same fixed precision. Keep
        // the row height separate so rounding never depends on the font.
        let scale: CGFloat = 65_536
        let step = event.hasPreciseScrollingDeltas ? cell.height : 1
        guard let delta = Int(exactly: (event.scrollingDeltaY * scale).rounded()),
            let height = Int(exactly: (step * scale).rounded()), height > 0
        else { return nil }
        return PrismWheelSample(
            delta: delta, unitsPerLine: height, phase: event.wheelPhase,
            target: wheelTarget(event, cell: cell), modifiers: event.modifierFlags.terminalModifiers
        )
    }

    private func wheelTarget(_ event: NSEvent, cell: CGSize) -> PrismWheelSample.Target {
        guard !event.modifierFlags.contains(.shift) else { return .local }
        let location = event.locationInWindow
        let local = event.window == nil ? window?.convertPoint(fromScreen: location) : location
        let point = local.map { convert($0, from: nil) } ?? .zero
        return .cell(
            column: Int(exactly: (point.x / cell.width).rounded(.towardZero)) ?? 0,
            row: Int(exactly: (point.y / cell.height).rounded(.towardZero)) ?? 0)
    }
}

extension PrismSession {
    @discardableResult
    func wheel(_ sample: PrismWheelSample) -> PrismWheelReceipt {
        let receipt = admitWheel(sample)
        switch receipt.step.action {
        case .scroll:
            terminal.liveFind?.cancel()
            render(viewportMoved: true)
        case .report where receipt.admitted:
            terminal.liveFind?.cancel()
            drainInput(key: nil)
        case .report: sound()
        case nil: break
        }
        return receipt
    }
}

extension NSEvent {
    fileprivate var wheelPhase: PrismWheelSample.Phase {
        if momentumPhase.contains(.cancelled) || phase.contains(.cancelled) { return .cancelled }
        // A new touch can coincide with the old momentum ending. Its delta
        // starts the new gesture and must never complete the previous row.
        let direct = directPhase
        guard direct != .began, !momentumPhase.isEmpty else { return direct }
        if momentumPhase.contains(.ended) { return .momentumEnded }
        return momentumPhase.contains(.began) ? .momentumBegan : .momentumChanged
    }

    private var directPhase: PrismWheelSample.Phase {
        if phase.contains(.ended) { return .ended }
        if phase.contains(.began) || phase.contains(.mayBegin) { return .began }
        return phase.isEmpty ? .unphased : .changed
    }
}
