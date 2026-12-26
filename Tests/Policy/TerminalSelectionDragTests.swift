// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MoonRabbit

struct TerminalSelectionDragTests {
    @Test
    func onlyAnActiveSelectionDragCanLoseItsSource() {
        for changed in [true, false] {
            #expect(TerminalSelectionDrag.idle.invalidated(if: changed) == .idle)
            #expect(TerminalSelectionDrag.cancelled.invalidated(if: changed) == .cancelled)
        }
        #expect(TerminalSelectionDrag.tracking.invalidated(if: false) == .tracking)
        #expect(TerminalSelectionDrag.tracking.invalidated(if: true) == .cancelled)
    }
}
