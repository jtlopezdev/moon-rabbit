// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// One vertical movement. Measure the signed delta (positive up) and the
/// row height in the same integer units, for example 1/65,536 of a point.
public struct LiveWheelSample: Equatable, Sendable {
    public enum Phase: Sendable {
        case unphased
        case began, changed, ended, cancelled
        case momentumBegan, momentumChanged, momentumEnded
    }

    public enum Target: Equatable, Sendable {
        case local
        case cell(column: Int, row: Int)
    }

    public let delta: Int
    public let unitsPerLine: Int
    public let phase: Phase
    public let target: Target
    public let modifiers: LiveKey.Modifiers

    public init(lines: Int, column: Int, row: Int, modifiers: LiveKey.Modifiers = []) {
        self.init(
            delta: lines, unitsPerLine: 1, phase: .unphased,
            target: .cell(column: column, row: row), modifiers: modifiers)
    }

    public init(
        delta: Int, unitsPerLine: Int, phase: Phase, target: Target,
        modifiers: LiveKey.Modifiers = []
    ) {
        self.delta = delta
        self.unitsPerLine = unitsPerLine
        self.phase = phase
        self.target = target
        self.modifiers = modifiers
    }
}

public enum LiveWheelAction: Equatable, Sendable {
    case scroll(by: Int)
    case report([UInt8])
}

/// One sample, its requested action and the actual reader offset after
/// local scrolling. A report is still a proposal awaiting host admission.
public struct LiveWheelStep: Equatable, Sendable {
    public let sample: LiveWheelSample
    public let action: LiveWheelAction?
    public let scrolledBack: Int
}

extension LiveSession {
    /// Consume the sample and apply any local scroll exactly once. For a
    /// report, call input(_:) only if the host admits the proposed bytes.
    public mutating func applyWheel(_ sample: LiveWheelSample) -> LiveWheelStep {
        let action = consumeWheel(sample)
        if case .scroll(let lines) = action { scroll(by: lines) }
        return LiveWheelStep(sample: sample, action: action, scrolledBack: scrolledBack)
    }

    /// Consume the distance once, even if the host declines a proposed report.
    /// Apply the returned action with scroll(by:) or, after admission, input(_:).
    public mutating func consumeWheel(_ sample: LiveWheelSample) -> LiveWheelAction? {
        guard phase != .closed, phase != .ready else { return nil }
        let lines = wheel.consume(sample)
        guard lines != 0 else { return nil }
        if case .cell(let column, let row) = sample.target,
            let bytes = wheelReport(
                lines: lines, column: column, row: row, modifiers: sample.modifiers)
        {
            return .report(bytes)
        }
        return .scroll(by: lines)
    }
}

struct LiveWheelAccumulator: Sendable {
    private var previous = LiveWheelSample.Phase.cancelled
    private var height = 0
    private var remainder = 0

    mutating func consume(_ sample: LiveWheelSample) -> Int {
        guard sample.unitsPerLine > 0, sample.phase != .cancelled else {
            self = Self()
            return 0
        }
        if height != sample.unitsPerLine || !continues(with: sample.phase) { remainder = 0 }
        height = sample.unitsPerLine
        previous = sample.phase
        // Overflow requires two like signs and a height of at least two,
        // so the signed double-width sum still has an Int quotient.
        let (total, overflow) = remainder.addingReportingOverflow(sample.delta)
        let step =
            overflow
            ? height.dividingFullWidth((high: remainder < 0 ? -1 : 0, low: UInt(bitPattern: total)))
            : total.quotientAndRemainder(dividingBy: height)
        remainder = step.remainder
        return step.quotient
    }

    private func continues(with phase: LiveWheelSample.Phase) -> Bool {
        switch phase {
        case .began, .cancelled: false
        case .unphased: previous == .unphased
        case .changed, .ended: previous == .began || previous == .changed
        case .momentumBegan: previous == .ended || previous == .changed || previous == .began
        case .momentumChanged, .momentumEnded:
            previous == .momentumBegan || previous == .momentumChanged
        }
    }
}
