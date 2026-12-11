// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
struct TerminalPanePickerViewport {
    private let id: UUID
    private let offset: CGFloat

    static func visibleDocumentRect(in table: NSTableView) -> NSRect {
        // AppKit keeps the clip's viewport while the picker temporarily hides the list.
        table.enclosingScrollView?.documentVisibleRect ?? table.visibleRect
    }

    init?(table: NSTableView, rows: [TerminalPaneChoice]) {
        let visible = Self.visibleDocumentRect(in: table)
        let row = table.rows(in: visible).location
        guard rows.indices.contains(row) else { return nil }
        id = rows[row].id
        offset = visible.minY - table.rect(ofRow: row).minY
    }

    func restore(in table: NSTableView, rows: [TerminalPaneChoice]) {
        guard let row = rows.firstIndex(where: { $0.id == id }) else { return }
        let frame = table.rect(ofRow: row)
        // Show the title when the part of the row the user could see has disappeared.
        let inset = offset < frame.height ? offset : 0
        table.scroll(NSPoint(x: Self.visibleDocumentRect(in: table).minX, y: frame.minY + inset))
    }
}
