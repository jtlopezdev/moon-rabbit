// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import MoonRabbit

struct DraftPaneLayoutTests {
    @Test
    func fullAndCompactReviewHaveDisjointSurfaces() {
        let ample = DraftPaneLayout(
            size: CGSize(width: 500, height: 746), expanded: true, preview: true, find: true)
        #expect(ample.showsTerminal && ample.height == 602)
        #expect(ample.document == CGSize(width: 500, height: 602))
        let short = DraftPaneLayout(
            size: CGSize(width: 350, height: 545), expanded: true, preview: false, find: false)
        #expect(!short.showsTerminal && short.height == 545)
        #expect(short.document == CGSize(width: 350, height: 545))
        let tiny = DraftPaneLayout(
            size: CGSize(width: 124, height: 130), expanded: true, preview: false, find: true)
        #expect(!tiny.showsTerminal && tiny.height == 130)
        #expect(tiny.document == CGSize(width: 350, height: 434))
        let bar = DraftPaneLayout(
            size: CGSize(width: 320, height: 92), expanded: false, preview: false, find: false)
        #expect(bar.showsTerminal && bar.height == 40)
        #expect(bar.document == CGSize(width: 350, height: 40))
        let minimum = DraftPaneLayout(
            size: CGSize(width: 124, height: 52), expanded: false, preview: true, find: true)
        #expect(minimum.showsTerminal && minimum.height == 30)
    }
}
