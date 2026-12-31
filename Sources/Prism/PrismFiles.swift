// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismTerminalView {
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard fileSession?.isRunning == true, sender.draggingSourceOperationMask.contains(.copy)
        else { return [] }
        let board = sender.draggingPasteboard
        let files = board.canReadObject(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return files || board.availableType(from: TerminalFilePromises.draggedTypes) != nil
            ? .copy : []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        draggingEntered(sender) == .copy
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard draggingEntered(sender) == .copy, let session = fileSession,
            let target = session.targets.snapshot()
        else { return false }
        let drop = TerminalDropItems(sender.draggingPasteboard)
        guard !drop.items.isEmpty, window?.attachedSheet == nil,
            window?.makeFirstResponder(self) == true
        else { return false }
        if let text = drop.immediateText {
            return session.insertDrop(text, for: target)
        }
        return receiveDrop(drop.items, for: target)
    }

    func receiveDrop(_ items: [TerminalDropItem], for target: TerminalInputTarget) -> Bool {
        guard let session = fileSession, session.targets.snapshot() === target else { return false }
        return filePromises.receive(items) { [weak session] files in
            guard let text = TerminalFileDrop.pasteText(for: files.map(\.path)) else {
                return false
            }
            return session?.insertDrop(text + " ", for: target) == true
        }
    }

    // An insertion point on the right half of the last glyph belongs to the next character.
    private func linkIndex(at point: NSPoint) -> Int? {
        guard let layoutManager, let textContainer else { return nil }
        let local = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = layoutManager.glyphIndex(for: local, in: textContainer)
        guard glyph < layoutManager.numberOfGlyphs else { return nil }
        let range = NSRange(location: glyph, length: 1)
        guard layoutManager.boundingRect(forGlyphRange: range, in: textContainer).contains(local)
        else { return nil }
        return layoutManager.characterIndexForGlyph(at: glyph)
    }

    override func mouseDown(with event: NSEvent) {
        linkPress = nil
        if beginMouse(.left, with: event) { return }
        liveFind?.cancel()
        if event.modifierFlags.contains(.command), let session = fileSession {
            let point = convert(event.locationInWindow, from: nil)
            if let index = linkIndex(at: point) {
                if session.links.follow(at: index) { return }
                if let token = session.links.link(at: index),
                    window?.makeFirstResponder(self) == true
                {
                    linkPress = (token, false)
                    return
                }
            }
        }
        trackSelection(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        if dragMouse(.left, with: event) { return }
        guard linkPress != nil else { return super.mouseDragged(with: event) }
        linkPress?.dragged = true
    }

    override func mouseUp(with event: NSEvent) {
        if endMouse(.left, with: event) { return }
        guard let press = linkPress else { return super.mouseUp(with: event) }
        linkPress = nil
        guard !press.dragged, event.modifierFlags.contains(.command), let session = fileSession,
            let index = linkIndex(at: convert(event.locationInWindow, from: nil)),
            session.links.link(at: index) == press.link
        else { return }
        session.links.present(press.link, at: index)
    }
}

extension PrismSession {
    fileprivate func insertDrop(_ text: String, for target: TerminalInputTarget) -> Bool {
        guard isRunning, isActivePane?() != false, targets.snapshot() === target else {
            return false
        }
        var accepted = false
        targets.insertFiles { accepted = clipboard.paste(text) }
        return accepted
    }
}
