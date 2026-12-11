// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

struct SplitDividerGeometry {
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
        for fraction: Double?, nativeMinimum: CGFloat, nativeMaximum: CGFloat,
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
        let desired = usableExtent * CGFloat(Self.validFraction(fraction) ?? 0.5)
        return min(max(desired, lower), upper)
    }
}
