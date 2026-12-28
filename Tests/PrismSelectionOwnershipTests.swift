// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct PrismSelectionOwnershipTests {
    private func page(underline: Bool) -> [[PrismViewCell]] {
        ["A🦊", "B A🦊B"].map { row in
            row.map { PrismViewCell(text: String($0), underline: underline) }
        }
    }

    @Test
    func aRepaintKeepsTheSelectionMadeDuringEditing() throws {
        let view = PrismTerminalView(frame: NSRect(x: 0, y: 0, width: 400, height: 180))
        view.show(page(underline: false), cursor: nil, joins: [false, true], revision: 1)
        let storage = try #require(view.textStorage)
        try #require(view.string == "A🦊\nB A🦊B")
        view.setSelectedRange(NSRange(location: 0, length: 5))
        let edit = SelectionEdit(view)
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
        ) { _ in
            MainActor.assumeIsolated { edit.moveSelection() }
        }
        defer { center.removeObserver(token) }
        view.show(page(underline: true), cursor: nil, joins: [false, true], revision: 2)
        #expect(edit.masks == [.editedAttributes])
        #expect(view.selectedRange() == edit.newer)
        #expect(view.selectionAffinity == .upstream)
        #expect(view.accessibilitySelectedTextRange() == NSRange(location: 5, length: 4))
        let style = storage.attribute(.underlineStyle, at: 6, effectiveRange: nil) as? Int
        #expect(style == NSUnderlineStyle.single.rawValue)
    }

    @Test(arguments: [NSSelectionAffinity.upstream, .downstream])
    func updatingAndRemovingStyleKeepsTheWrappedCaret(affinity: NSSelectionAffinity) throws {
        let view = PrismTerminalView(frame: NSRect(x: 0, y: 0, width: 400, height: 180))
        view.show(page(underline: false), cursor: nil, joins: [false, true], revision: 1)
        // The two physical sides of this seam have the same logical offset.
        let caret = NSRange(location: affinity == .upstream ? 3 : 4, length: 0)
        view.setSelectedRanges([NSValue(range: caret)], affinity: affinity, stillSelecting: true)
        try #require(view.selectionAffinity == affinity)
        for underline in [true, false] {
            view.show(page(underline: underline), cursor: nil, joins: [false, true], revision: 2)
            #expect(view.selectedRange() == caret)
            #expect(view.selectionAffinity == affinity)
            #expect(view.accessibilitySelectedTextRange() == NSRange(location: 3, length: 0))
            let style = view.textStorage?.attribute(.underlineStyle, at: 4, effectiveRange: nil)
            #expect(style as? Int == (underline ? NSUnderlineStyle.single.rawValue : 0))
        }
    }

    @Test
    func aChangedWrapOrDifferentSourceStillRetiresTheSelection() {
        let view = PrismTerminalView(frame: NSRect(x: 0, y: 0, width: 400, height: 180))
        view.show(page(underline: false), cursor: nil, joins: [false, true], revision: 1)
        view.setSelectedRange(NSRange(location: 0, length: 5))
        view.show(page(underline: true), cursor: nil, joins: [false, false], revision: 2)
        #expect(view.selectedRange().length == 0)
        view.show([[PrismViewCell(text: "\u{2028}")]], cursor: nil, revision: 3)
        view.setSelectedRange(NSRange(location: 0, length: 1))
        let original = view.string
        view.show([[PrismViewCell(text: "\u{2029}")]], cursor: nil, revision: 4)
        #expect(view.string == original)
        #expect(view.selectedRange().length == 0)
        #expect(view.accessibilityValue() == "\u{2029}")
    }
}

@MainActor
private final class SelectionEdit {
    let view: PrismTerminalView
    let newer = NSRange(location: 6, length: 4)
    var masks = [NSTextStorageEditActions]()

    init(_ view: PrismTerminalView) { self.view = view }

    func moveSelection() {
        guard let storage = view.textStorage else { return }
        masks.append(storage.editedMask)
        view.setSelectedRange(newer, affinity: .upstream, stillSelecting: true)
    }
}
