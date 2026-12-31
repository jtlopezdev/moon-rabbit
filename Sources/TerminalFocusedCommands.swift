// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    var focusedCommandSession: (any TerminalSession)? {
        activeController?.focusedCommandSession
    }

    var focusedSheetSource: (window: NSWindow, session: any TerminalSession)? {
        guard let controller = activeController, let window = controller.window,
            window.canPresentSheet, let session = controller.focusedCommandSession
        else { return nil }
        return (window, session)
    }

    @objc func clearScrollback(_ item: NSMenuItem) {
        guard let session = focusedCommandSession, session.hasScrollableHistory else { return }
        session.clearScrollback()
    }

    @objc func exportScrollback(_ item: NSMenuItem) {
        guard let source = focusedSheetSource else { return }
        scrollbackExports.capture(
            from: source.session, in: source.window, log: copyActivity?.runtime)
    }

    @objc func insertFilePaths(_ item: NSMenuItem) {
        guard let (window, session) = focusedSheetSource, session.isRunning else { return }
        guard let insert = session.prepareFileInsertion() else {
            showFilePathError(
                "Moon Rabbit can’t verify which program would receive the paths. Try again at the shell prompt.",
                in: window)
            return
        }
        chooseFilePaths(window) { [weak self, weak session] urls in
            guard !urls.isEmpty, let session, let source = self?.focusedSheetSource,
                source.session === session, session.isRunning
            else { return }
            guard urls.allSatisfy(\.isFileURL),
                let text = TerminalFileDrop.pasteText(for: urls.map(\.path))
            else {
                showFilePathError(
                    "Choose local files or folders without control characters in their names.",
                    in: source.window)
                return
            }
            insert(text)
        }
    }

    @objc func useSelectionForFind(_ item: NSMenuItem) {
        if let reader = focusedReader { return reader.find(item) }
        guard let session = focusedCommandSession, session.canUseSelectionForFind else { return }
        guard let copyActivity else { return session.find(item) }
        copyActivity.runtime.measure(.useSelectionForFind) { (session.find(item), .dispatched) }
    }

    @objc func toggleOptionAsMeta(_ item: NSMenuItem) {
        focusedCommandSession?.optionAsMetaKey.toggle()
    }
}
