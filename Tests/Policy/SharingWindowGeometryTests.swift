// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MoonRabbit

struct SharingWindowGeometryTests {
    private let frame = CGRect(x: 180, y: 80, width: 720, height: 482)
    private let minimum = CGSize(width: 260, height: 150)

    @Test
    func preservesTheGridAndRestoresOnlyAnUntouchedFrame() {
        let geometry = SharingWindowGeometry(
            frame: frame, minimumSize: minimum, chromeHeight: 32,
            available: CGRect(x: 0, y: 0, width: 1440, height: 900))
        #expect(geometry.expanded == CGRect(x: 180, y: 80, width: 1108, height: 482))
        #expect(geometry.minimum == CGSize(width: 648, height: 482))
        #expect(geometry.withoutSidebar(geometry.expanded) == frame)
        let resized = geometry.expanded.insetBy(dx: -10, dy: -10)
        #expect(geometry.withoutSidebar(resized) == resized)
    }

    @Test
    func fitsOtherDisplaysAndLeavesFullScreenAlone() {
        let screen = CGRect(x: -900, y: -200, width: 900, height: 490)
        let geometry = SharingWindowGeometry(
            frame: frame, minimumSize: minimum, chromeHeight: 32, available: screen)
        #expect(geometry.expanded == CGRect(x: -900, y: -192, width: 900, height: 482))
        let fixed = SharingWindowGeometry(
            frame: screen, minimumSize: minimum, chromeHeight: 32, available: nil)
        #expect(fixed.expanded == screen)
        let tiny = SharingWindowGeometry(
            frame: CGRect(x: -700, y: -200, width: 260, height: 150),
            minimumSize: minimum, chromeHeight: 32, available: screen)
        #expect(tiny.expanded.origin == CGPoint(x: -700, y: -200))
        #expect(tiny.expanded.size == tiny.minimum)
    }
}
