// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MoonRabbit

struct AttentionPaneTests {
    private static let waiting = AttentionPane(needsInput: true, canReveal: true)
    private static let idle = AttentionPane(needsInput: false, canReveal: true)
    private static let behindSheet = AttentionPane(needsInput: true, canReveal: false)

    @Test(arguments: [
        ([waiting, idle, waiting, idle, waiting], 0, 2),
        ([waiting, idle, waiting, idle, waiting], 2, 4),
        ([waiting, idle, waiting, idle, waiting], 4, 0),
        ([waiting, waiting, waiting], 1, 2),
        ([idle, waiting, behindSheet], 0, 1),
        ([waiting, waiting, behindSheet], 1, 0),
        ([behindSheet, idle, waiting], 0, 2),
        ([idle, behindSheet, idle], 1, nil),
    ])
    func cyclesInOrderRegardlessOfWhoHasKeyboardFocus(
        panes: [AttentionPane], active: Int, expected: Int?
    ) {
        for focused in [true, false] {
            #expect(
                AttentionPane.next(in: panes, active: active, activeHasKeyboardFocus: focused)
                    == expected)
        }
    }

    @Test(arguments: [
        ([waiting], 0), ([waiting, idle], 0), ([waiting, behindSheet], 0),
        ([idle, waiting], 1), ([behindSheet, waiting, idle], 1),
    ])
    func returnsToTheActivePaneOnlyWhenItNeedsFocus(panes: [AttentionPane], active: Int) {
        #expect(
            AttentionPane.next(in: panes, active: active, activeHasKeyboardFocus: false) == active)
        #expect(AttentionPane.next(in: panes, active: active, activeHasKeyboardFocus: true) == nil)
    }

    @Test(arguments: [nil, -1, 3] as [Int?])
    func startsAtTheFirstAvailablePaneWithoutAValidAnchor(active: Int?) {
        let panes = [Self.behindSheet, Self.waiting, Self.waiting]
        #expect(AttentionPane.next(in: panes, active: active, activeHasKeyboardFocus: false) == 1)
    }

    @Test
    func emptyWindowsAndIdlePanesHaveNoDestination() {
        #expect(AttentionPane.next(in: [], active: nil, activeHasKeyboardFocus: false) == nil)
        let panes = [Self.idle, Self.idle]
        #expect(AttentionPane.next(in: panes, active: 0, activeHasKeyboardFocus: false) == nil)
    }
}
