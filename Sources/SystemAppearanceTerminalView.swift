// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm

@MainActor
final class SystemAppearanceTerminalView: LocalProcessTerminalView {
    private var theme: TerminalTheme?
    private let filePromises = TerminalFilePromises()
    weak var links: TerminalLinks?
    var onClipboardWrite: (@MainActor (Data) -> Void)?
    var onLinkRequest: (@MainActor (TerminalLinkRequest) -> Bool)?
    var chooseScrollbackDestination: ScrollbackDestinationChooser =
        chooseScrollbackExportDestination

    private var canHandleTerminalMenuAction: Bool {
        window?.firstResponder === self && window?.attachedSheet == nil
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(clearTerminalScrollback(_:)) {
            return canHandleTerminalMenuAction && canScroll
        }
        if item.action == #selector(useSelectionForFind(_:)) { return canUseSelectionForFind }
        if item.action == #selector(exportTerminalScrollback(_:)) { return exportWindow != nil }
        return super.validateUserInterfaceItem(item)
    }

    @objc func clearTerminalScrollback(_ sender: Any?) {
        guard canHandleTerminalMenuAction else { return }
        clearScrollback()
    }

    private var canUseSelectionForFind: Bool {
        canHandleTerminalMenuAction && getSelection()?.isEmpty == false
    }

    @objc func useSelectionForFind(_ sender: NSMenuItem) {
        guard canUseSelectionForFind else { return }
        performFindPanelAction(sender)
    }

    private var exportWindow: TerminalWindow? {
        guard canHandleTerminalMenuAction, let window = window as? TerminalWindow,
            window.canPresentSheet, window.scrollbackExports != nil
        else { return nil }
        return window
    }

    @objc func exportTerminalScrollback(_ sender: Any?) {
        guard let window = exportWindow else { return }
        window.scrollbackExports?.present(
            scrollbackExportData(), in: window, choose: chooseScrollbackDestination)
    }

    override func clipboardCopy(source: TerminalView, content: Data) {
        onClipboardWrite?(content)
    }

    override func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        if onLinkRequest?(request) != true {
            super.requestOpenLink(source: source, request: request)
        }
    }

    override func presentLinkAlert(_ presentation: TerminalLinkAlert) {
        links?.presentDefaultAlert(presentation)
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
            else { return false }
            self.pasteText(text + " ")
            return true
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    func followSystemScrollerStyle() {
        stopFollowingSystemScrollerStyle()
        NotificationCenter.default.addObserver(
            self, selector: #selector(scrollerStyleChanged(_:)),
            name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        applyPreferredScrollerStyle()
    }

    func stopFollowingSystemScrollerStyle() {
        NotificationCenter.default.removeObserver(
            self, name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    }

    @objc private func scrollerStyleChanged(_ notification: Notification) {
        applyPreferredScrollerStyle()
    }

    private func applyPreferredScrollerStyle() {
        let preferred = NSScroller.preferredScrollerStyle
        guard scrollerStyle != preferred else { return }
        scrollerStyle = preferred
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
