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

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), let session = fileSession {
            let point = convert(event.locationInWindow, from: nil)
            let index = characterIndexForInsertion(at: point)
            if let token = PrismLinks.token(in: string, at: index, joins: joins),
                window?.makeFirstResponder(self) == true
            {
                session.links.present(token)
                return
            }
        }
        super.mouseDown(with: event)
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
