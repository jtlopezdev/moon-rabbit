// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct TerminalBadgePixels {
    static let dimension = 14
    let rows: [Substring]

    init(_ grid: String) {
        rows = grid.split(separator: "\n")
    }
}
