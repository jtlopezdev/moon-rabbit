// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    private var focusedCommandSession: (any TerminalSession)? {
        activeController?.focusedCommandSession
    }

    private var focusedSheetSource: (window: NSWindow, session: any TerminalSession)? {
        guard let controller = activeController, let window = controller.window,
            window.canPresentSheet, let session = controller.focusedCommandSession
        else { return nil }
        return (window, session)
    }

    func validateFocusedTerminalCommand(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(clearScrollback(_:)):
            return focusedCommandSession?.hasScrollableHistory == true
        case #selector(exportScrollback(_:)), #selector(insertFilePaths(_:)):
            return canChooseFile(for: item)
        case #selector(useSelectionForFind(_:)):
            return focusedReader?.hasTextSelection
                ?? (focusedCommandSession?.hasTextSelection == true)
        case #selector(toggleOptionAsMeta(_:)):
            let session = focusedCommandSession
            item.state = session?.optionAsMetaKey == true ? .on : .off
            return session != nil
        default: return true
        }
    }

    private func canChooseFile(for item: NSMenuItem) -> Bool {
        guard let source = focusedSheetSource else { return false }
        return item.action == #selector(exportScrollback(_:)) || source.session.isRunning
    }

    @objc func clearScrollback(_ item: NSMenuItem) {
        guard let session = focusedCommandSession, session.hasScrollableHistory else { return }
        session.clearScrollback()
    }

    @objc func exportScrollback(_ item: NSMenuItem) {
        guard let source = focusedSheetSource else { return }
        let snapshot =
            copyActivity?.runtime.measure(.exportScrollback) {
                (source.session.scrollbackExportData(), .captured)
            } ?? source.session.scrollbackExportData()
        scrollbackExports.present(snapshot, in: source.window)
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
        guard let session = focusedCommandSession, session.hasTextSelection else { return }
        guard let copyActivity else { return session.find(item) }
        copyActivity.runtime.measure(.useSelectionForFind) { (session.find(item), .dispatched) }
    }

    @objc func toggleOptionAsMeta(_ item: NSMenuItem) {
        focusedCommandSession?.optionAsMetaKey.toggle()
    }
}
