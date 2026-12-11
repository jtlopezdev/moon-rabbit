// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import MoonRabbit

struct TerminalWorkspaceFrameTests {
    @Test
    func fitsToDisplayWithGreatestOverlapEvenWithNegativeOrigin() {
        let second = CGRect(x: -800, y: -150, width: 800, height: 850)
        let frame = CGRect(x: -500, y: -210, width: 675, height: 380)
        #expect(
            fit(frame, screens: [primary, second])
                == CGRect(x: -675, y: -150, width: 675, height: 380))
    }

    @Test
    func fullyDetachedOversizedWindowFitsTheFirstUsableDisplay() {
        let frame = CGRect(x: 5000, y: -3500, width: 1200, height: 800)
        let unusable = CGRect(x: 0, y: 0, width: 50, height: 50)
        let other = CGRect(x: -900, y: 0, width: 900, height: 600)
        #expect(fit(frame, screens: [.null, unusable, primary, other]) == primary)
    }

    @Test
    func fitsAFrameToTheNativeTabGroupMinimumBeforePositioningIt() {
        let frame = CGRect(x: 700, y: 455, width: 260, height: 150)
        let fitted = TerminalWorkspaceFrame.fit(
            frame, in: [primary], minimumSize: CGSize(width: 260, height: 150),
            nativeMinimumSize: CGSize(width: 260, height: 186))
        #expect(fitted == CGRect(x: 640, y: 414, width: 260, height: 186))
    }

    @Test
    func preservesFrameThatAlreadyFitsIncludingTheMinimumSize() {
        let frame = CGRect(x: 640, y: 450, width: 260, height: 150)
        #expect(fit(frame, screens: [primary]) == frame)
    }

    @Test(arguments: [
        nil as CGRect?, .zero, .null, .infinite,
        CGRect(x: 900, y: 600, width: 1, height: 150),
        CGRect(x: 900, y: 600, width: 260, height: 1),
        CGRect(x: 0, y: 0, width: -480, height: 300),
        CGRect(x: 0, y: 0, width: 480, height: -300),
        CGRect(
            x: CGFloat.greatestFiniteMagnitude, y: 0, width: .greatestFiniteMagnitude, height: 250),
    ])
    func unusableSavedFrameFallsBackToDefault(_ frame: CGRect?) {
        #expect(fit(frame, screens: [primary]) == nil)
    }

    @Test
    func fallsBackToDefaultWhenThereIsNoUsableDisplay() {
        #expect(fit(CGRect(x: 80, y: 50, width: 470, height: 300), screens: []) == nil)
    }

    @Test(arguments: [
        CGRect(x: 0, y: 0, width: 0, height: 150),
        CGRect(x: 0, y: 0, width: 260, height: 0),
    ])
    func emptyFrameIsUnusableEvenWithoutAMinimumSize(_ frame: CGRect) {
        #expect(TerminalWorkspaceFrame.fit(frame, in: [primary], minimumSize: .zero) == nil)
    }

    private var primary: CGRect { CGRect(x: 0, y: 0, width: 900, height: 600) }

    private func fit(_ frame: CGRect?, screens: [CGRect]) -> CGRect? {
        TerminalWorkspaceFrame.fit(
            frame, in: screens, minimumSize: CGSize(width: 260, height: 150))
    }
}
