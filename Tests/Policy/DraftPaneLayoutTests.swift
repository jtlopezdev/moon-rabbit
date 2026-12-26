// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import MoonRabbit

struct DraftPaneLayoutTests {
    @Test
    func editingKeepsRoomForTheReceivingPrompt() {
        let size = CGSize(width: 355, height: 418)
        let editor = DraftPaneLayout(size: size, expanded: true, preview: false, find: false)
        #expect(editor.height == 306 && editor.showsTerminal)
        let multiple = DraftPaneLayout(
            size: CGSize(width: 355, height: 442), expanded: true, preview: false, find: false,
            multiple: true)
        #expect(multiple.height == 330 && multiple.showsTerminal)
    }

    @Test
    func fullAndCompactReviewHaveDisjointSurfaces() {
        let ample = DraftPaneLayout(
            size: CGSize(width: 500, height: 746), expanded: true, preview: true, find: true)
        #expect(ample.showsTerminal && ample.height == 506)
        #expect(ample.document == CGSize(width: 500, height: 506))
        let short = DraftPaneLayout(
            size: CGSize(width: 350, height: 417), expanded: true, preview: false, find: false)
        #expect(!short.showsTerminal && short.height == 417)
        #expect(short.document == CGSize(width: 350, height: 417))
        let tiny = DraftPaneLayout(
            size: CGSize(width: 124, height: 130), expanded: true, preview: false, find: true)
        #expect(!tiny.showsTerminal && tiny.height == 130)
        #expect(tiny.document == CGSize(width: 350, height: 338))
        let bar = DraftPaneLayout(
            size: CGSize(width: 320, height: 92), expanded: false, preview: false, find: false)
        #expect(bar.showsTerminal && bar.height == 40)
        #expect(bar.document == CGSize(width: 350, height: 40))
        let minimum = DraftPaneLayout(
            size: CGSize(width: 124, height: 52), expanded: false, preview: true, find: true)
        #expect(minimum.showsTerminal && minimum.height == 30)
    }
}
