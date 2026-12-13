// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

typealias TerminalFileInsertion = @MainActor (String) -> Void
typealias FilePathReply = @MainActor ([URL]) -> Void
typealias FilePathChooser = @MainActor (NSWindow, @escaping FilePathReply) -> Void

extension NSOpenPanel {
    func choosePaths(in window: NSWindow, reply: @escaping FilePathReply) {
        message = "Choose files or folders to insert their paths in the terminal."
        prompt = "Insert"
        canChooseFiles = true
        canChooseDirectories = true
        allowsMultipleSelection = true
        resolvesAliases = false
        canDownloadUbiquitousContents = false
        canResolveUbiquitousConflicts = false
        beginSheetModal(for: window) { response in
            let files = response == .OK ? self.urls : []
            // AppKit can invoke the completion while the sheet is still attached.
            self.orderOut(nil)
            reply(files)
        }
    }
}

@MainActor
func showFilePathError(_ message: String, in window: NSWindow) {
    let alert = NSAlert()
    alert.messageText = "Couldn’t Insert File Paths"
    alert.informativeText = message
    alert.addButton(withTitle: "OK")
    alert.beginSheetModal(for: window, completionHandler: nil)
}
