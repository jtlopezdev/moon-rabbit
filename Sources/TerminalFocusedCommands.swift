// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    private var focusedCommandSession: (any TerminalSession)? {
        activeController?.focusedCommandSession
    }

    private var exportSource: (window: NSWindow, session: any TerminalSession)? {
        guard let controller = activeController, let window = controller.window,
            window.canPresentSheet, let session = controller.focusedCommandSession
        else { return nil }
        return (window, session)
    }

    func validateFocusedTerminalCommand(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(clearScrollback(_:)):
            return focusedCommandSession?.hasScrollableHistory == true
        case #selector(exportScrollback(_:)): return exportSource != nil
        case #selector(useSelectionForFind(_:)):
            return focusedCommandSession?.hasTextSelection == true
        case #selector(toggleOptionAsMeta(_:)):
            let session = focusedCommandSession
            item.state = session?.optionAsMetaKey == true ? .on : .off
            return session != nil
        default: return true
        }
    }

    @objc func clearScrollback(_ item: NSMenuItem) {
        guard let session = focusedCommandSession, session.hasScrollableHistory else { return }
        session.clearScrollback()
    }

    @objc func exportScrollback(_ item: NSMenuItem) {
        guard let source = exportSource else { return }
        scrollbackExports.present(source.session.scrollbackExportData(), in: source.window)
    }

    @objc func useSelectionForFind(_ item: NSMenuItem) {
        guard let session = focusedCommandSession, session.hasTextSelection else { return }
        session.find(item)
    }

    @objc func toggleOptionAsMeta(_ item: NSMenuItem) {
        focusedCommandSession?.optionAsMetaKey.toggle()
    }
}
