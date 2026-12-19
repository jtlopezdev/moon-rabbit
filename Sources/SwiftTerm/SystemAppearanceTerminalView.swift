// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm

@MainActor
final class SystemAppearanceTerminalView: LocalProcessTerminalView {
    private var theme: TerminalTheme?
    private let filePromises = TerminalFilePromises()
    private(set) lazy var inputTargets = TerminalInputTargets(
        foregroundJob: process.makeForegroundJobReader())
    weak var links: TerminalLinks?
    var copyActivity: TerminalCopyActivity?
    var onClipboardWrite: (@MainActor (Data) -> Void)?
    var onLinkRequest: (@MainActor (TerminalLinkRequest) -> Bool)?

    #if DEBUG || MOON_RABBIT_EXPERIMENTAL || MOON_RABBIT_ACCESSIBILITY_TESTS
        override func copy(_ sender: Any) {
            guard let copyActivity else { return super.copy(sender) }
            copySelection(recording: copyActivity) { [selectionPasteboard] text in
                selectionPasteboard.clearContents()
                return selectionPasteboard.setString(text, forType: .string)
            }
        }
    #endif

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

    func prepareFileInsertion() -> TerminalFileInsertion? {
        guard process.running, let target = inputTargets.snapshot() else { return nil }
        return { [weak self] text in
            guard let self, self.process.running, self.inputTargets.snapshot() === target else {
                return
            }
            // Treat a menu insertion as fresh keyboard input, invalidating older pending input.
            self.pasteText(text)
        }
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
        guard !drop.items.isEmpty, window?.makeFirstResponder(self) == true
        else { return false }
        if let text = drop.immediateText {
            inputTargets.insertFiles { pasteText(text) }
            return true
        }
        return receiveDrop(drop.items)
    }

    private func allowsDrop(_ sender: any NSDraggingInfo) -> Bool {
        process.running && sender.draggingSourceOperationMask.contains(.copy)
    }

    func receiveDrop(_ items: [TerminalDropItem]) -> Bool {
        guard !items.isEmpty, process.running,
            let target = inputTargets.snapshot()
        else { return false }
        return filePromises.receive(items) { [weak self] files in
            guard let self, self.process.running,
                let text = TerminalFileDrop.pasteText(for: files.map(\.path)),
                self.inputTargets.snapshot() === target
            else { return false }
            self.inputTargets.insertFiles { self.pasteText(text + " ") }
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
        updateColorScheme(effectiveAppearance.usesDarkPalette ? .dark : .light)
        refreshSelectionColors()
    }

    func refreshSelectionColors() {
        guard let theme else { return }
        let colors = theme.indicatorColors(
            against: effectiveBackgroundColor, appearance: effectiveAppearance)
        if selectedTextBackgroundColor != colors.fill { selectedTextBackgroundColor = colors.fill }
        if selectedTextForegroundColor != colors.text { selectedTextForegroundColor = colors.text }
    }
}

@MainActor
struct TerminalDropItems {
    let items: [TerminalDropItem]

    var immediateText: String? {
        var paths: [String] = []
        for item in items {
            guard case .file(let file) = item else { return nil }
            paths.append(file.path)
        }
        return TerminalFileDrop.pasteText(for: paths)
    }

    init(_ board: NSPasteboard) {
        // AppKit picks the first matching class for each item.
        let objects =
            board.readObjects(
                forClasses: [NSFilePromiseReceiver.self, NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) ?? []
        items = objects.compactMap { object in
            if let receiver = object as? NSFilePromiseReceiver { return .promise(receiver) }
            guard let url = object as? URL, TerminalFileDrop.pasteText(for: [url.path]) != nil
            else { return nil }
            return .file(url)
        }
    }
}
