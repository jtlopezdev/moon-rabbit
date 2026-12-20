// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

import class SwiftTerm.LocalProcess

extension PrismSession {
    var view: NSView { terminal }
    var backgroundColor: NSColor { terminal.backgroundColor }
    var minimumViewportSize: CGSize { terminal.minimumViewportSize }
    var hasTextSelection: Bool { terminal.selectedRanges.contains { $0.rangeValue.length > 0 } }
    var supportsSemanticHistory: Bool { false }
    var optionAsMetaKey: Bool {
        get { terminal.optionAsMetaKey }
        set { terminal.optionAsMetaKey = newValue }
    }

    func foregroundActivity() -> TerminalForeground { process.foregroundSample().activity }
    func directorySample() -> ShellDirectorySample { process.directorySample() }

    func installAppearance(theme: TerminalTheme) { applyTheme(theme) }
    func applyTheme(_ theme: TerminalTheme) { terminal.applyTheme(theme) }
    func applyFont(_ font: NSFont) {
        terminal.applyFont(font.withSize(terminal.font?.pointSize ?? font.pointSize))
    }

    func zoomText(_ zoom: TerminalTextZoom) {
        let font = terminal.font ?? TerminalFontPreference.systemFont
        let size = zoom.size(after: Int(font.pointSize))
        terminal.applyFont(font.withSize(CGFloat(size)))
    }

    func find(_ sender: NSMenuItem) { terminal.performFindPanelAction(sender) }

    func performHistoryAction(_ action: TerminalHistoryAction) {
        if action == .returnToLive { scroll(by: .min) }
    }

    func prepareFileInsertion() -> TerminalFileInsertion? { preparePaste() }

    func preparePaste() -> (@MainActor (String) -> Void)? {
        guard isRunning, let target = targets.snapshot() else { return nil }
        return { [weak self] text in
            guard let self, targets.snapshot() === target, isActivePane?() != false else {
                return
            }
            paste(text)
        }
    }

    func paste(_ text: String) { clipboard.paste(text) }
}
