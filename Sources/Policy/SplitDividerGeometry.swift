// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

enum PaneResize {
    case grow
    case shrink

    fileprivate func position(
        from current: CGFloat, primary: Bool, step: CGFloat, within bounds: ClosedRange<CGFloat>
    ) -> CGFloat? {
        guard current.isFinite else { return nil }
        let advance = primary ? self == .grow : self == .shrink
        let desired = (current + (advance ? step : -step)).rounded()
        let position = min(max(desired, bounds.lowerBound), bounds.upperBound)
        // An even split of an odd extent can round to either neighbor on a 1× display.
        let movement = advance ? position - current : current - position
        return movement >= 1 ? position : nil
    }
}

struct SplitDividerGeometry {
    enum Target {
        case fraction(Double?)
        case resize(PaneResize, primary: Bool, from: CGFloat)
    }

    private let usableExtent: CGFloat?

    init(direction: SplitDirection, size: CGSize, thickness: CGFloat) {
        let extent = direction.extent(in: size) - thickness
        usableExtent = extent.isFinite && extent > 0 ? extent : nil
    }

    static func validFraction(_ fraction: Double?) -> Double? {
        guard let fraction, fraction > 0, fraction < 1 else { return nil }
        return fraction
    }

    func fraction(of primaryExtent: CGFloat) -> Double? {
        guard let usableExtent else { return nil }
        return Self.validFraction(Double(primaryExtent / usableExtent))
    }

    func position(
        for target: Target, nativeMinimum: CGFloat, nativeMaximum: CGFloat,
        minimumPaneExtent: CGFloat
    ) -> CGFloat? {
        guard let usableExtent,
            nativeMinimum.isFinite, nativeMaximum.isFinite,
            minimumPaneExtent.isFinite, minimumPaneExtent >= 0
        else { return nil }
        let paneExtent = min(minimumPaneExtent, usableExtent / 2)
        let lower = max(nativeMinimum, paneExtent)
        let upper = min(nativeMaximum, usableExtent - paneExtent)
        guard lower <= upper else { return nil }
        switch target {
        case .fraction(let fraction):
            let desired = usableExtent * CGFloat(Self.validFraction(fraction) ?? 0.5)
            return min(max(desired, lower), upper)
        case .resize(let action, let primary, let current):
            let step = max(1, (usableExtent / 10).rounded())
            return action.position(
                from: current, primary: primary, step: step, within: lower...upper)
        }
    }
}
