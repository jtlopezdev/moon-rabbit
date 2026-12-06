// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm

@MainActor
final class SystemAppearanceTerminalView: LocalProcessTerminalView {
    private var theme: TerminalTheme?
    private let filePromises = TerminalFilePromises()
    var onClipboardWrite: (@MainActor (Data) -> Void)?
    var onLinkRequest: (@MainActor (TerminalLinkRequest) -> Bool)?

    override func clipboardCopy(source: TerminalView, content: Data) {
        onClipboardWrite?(content)
    }

    override func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        if onLinkRequest?(request) != true {
            super.requestOpenLink(source: source, request: request)
        }
    }

    func registerFileDrops() {
        registerForDraggedTypes([.fileURL] + TerminalFilePromises.draggedTypes)
    }

    func discardPromisedFiles() {
        filePromises.removeAll()
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard allowsDrop(sender) else { return [] }
        let board = sender.draggingPasteboard
        let canReadFiles = board.canReadObject(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return canReadFiles || board.availableType(from: TerminalFilePromises.draggedTypes) != nil
            ? .copy : []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard allowsDrop(sender) else { return false }
        let drop = TerminalDropItems(sender.draggingPasteboard)
        let text = TerminalFileDrop.pasteText(for: drop.paths)
        guard text != nil || !drop.promises.isEmpty, window?.makeFirstResponder(self) == true
        else { return false }
        let receivingPromises = receivePromisedFiles(drop.promises)
        if let text {
            pasteText(receivingPromises ? text + " " : text)
        }
        return text != nil || receivingPromises
    }

    private func allowsDrop(_ sender: any NSDraggingInfo) -> Bool {
        process.running && sender.draggingSourceOperationMask.contains(.copy)
    }

    func receivePromisedFiles(_ receivers: [NSFilePromiseReceiver]) -> Bool {
        guard !receivers.isEmpty, process.running,
            let target = process.foregroundJob()
        else { return false }
        return filePromises.receive(receivers) { [weak self] file in
            guard let self, self.process.running,
                self.process.foregroundJob() == target,
                let text = TerminalFileDrop.pasteText(for: [file.path])
            else { return }
            self.pasteText(text + " ")
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    func applyTheme(_ theme: TerminalTheme) {
        guard self.theme != theme else { return }
        self.theme = theme
        refreshAppearance()
    }

    private func refreshAppearance() {
        guard let theme else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            setHostDefaultColors(
                foreground: theme.foregroundColor, background: theme.backgroundColor)
        }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        updateColorScheme(isDark ? .dark : .light)
    }
}

@MainActor
struct TerminalDropItems {
    let paths: [String]
    let promises: [NSFilePromiseReceiver]

    init(_ board: NSPasteboard) {
        // AppKit picks the first matching class for each item.
        let items =
            board.readObjects(
                forClasses: [NSFilePromiseReceiver.self, NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) ?? []
        paths = items.compactMap { ($0 as? URL)?.path }
        promises = items.compactMap { $0 as? NSFilePromiseReceiver }
    }
}
