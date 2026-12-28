// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Snapshot only fixture-owned boards with local, eagerly supplied data.
/// A write can change the contents without advancing changeCount.
struct HostedPasteboardState: Equatable {
    let changeCount: Int
    private let items: [[Entry]]?

    private struct Entry: Equatable {
        let type: NSPasteboard.PasteboardType
        let data: Data?
    }

    @MainActor
    init(_ board: NSPasteboard) {
        changeCount = board.changeCount
        items = board.pasteboardItems?.map { item in
            item.types.map { Entry(type: $0, data: item.data(forType: $0)) }
        }
    }
}
