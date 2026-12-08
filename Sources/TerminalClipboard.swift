// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm

@MainActor
final class TerminalClipboard {
    private weak var terminal: SystemAppearanceTerminalView?
    private let pasteboard: NSPasteboard
    private let isTargetWindow: @MainActor (NSWindow) -> Bool
    private let foregroundJob: @Sendable () -> TerminalForegroundJob?
    private weak var sheet: NSWindow?

    init(
        terminal: SystemAppearanceTerminalView, pasteboard: NSPasteboard,
        isTargetWindow: @escaping @MainActor (NSWindow) -> Bool,
        foregroundJob: (@Sendable () -> TerminalForegroundJob?)? = nil
    ) {
        let foregroundJob = foregroundJob ?? terminal.process.makeForegroundJobReader()
        self.terminal = terminal
        self.pasteboard = pasteboard
        self.isTargetWindow = isTargetWindow
        self.foregroundJob = foregroundJob
        terminal.selectionPasteboard = pasteboard
        terminal.textPasteApproval = (
            requirements: TerminalPastePolicy.additionalApproval(for:),
            confirm: { [weak self] _, reply in
                guard let self, let target = self.currentTarget() else { return reply(false) }
                self.confirm("Paste this text?", button: "Paste", to: target, reply: reply)
            }
        )
        terminal.clipboardReadRequestHandler = { [weak self] _ in
            guard let target = foregroundJob() else { return nil }
            return { [weak self] reply in
                guard let self else { return reply(nil) }
                self.confirmRead(from: target, reply: reply)
            }
        }
        terminal.onClipboardWrite = { [weak self] content in
            self?.write(content)
        }
    }

    func deactivate() {
        terminal?.onClipboardWrite = nil
        terminal?.clipboardReadRequestHandler = { _ in nil }
        terminal = nil
        guard let sheet else { return }
        self.sheet = nil
        sheet.sheetParent?.endSheet(sheet, returnCode: .alertSecondButtonReturn)
    }

    private func write(_ content: Data) {
        guard let terminal, let process = terminal.process,
            process.running, process.shellPid > 0,
            let window = terminal.window, isTargetWindow(window),
            focusedPane(in: window) === terminal,
            let text = String(data: content, encoding: .utf8)
        else { return }
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func confirmRead(
        from target: TerminalForegroundJob, reply: @escaping @MainActor (Data?) -> Void
    ) {
        let changeCount = pasteboard.changeCount
        confirm("Let this session read the clipboard?", button: "Allow Once", to: target) {
            [weak self, pasteboard] approved in
            guard approved, pasteboard.changeCount == changeCount else {
                reply(nil)
                return
            }
            let data = pasteboard.string(forType: .string)?.data(using: .utf8)
            guard pasteboard.changeCount == changeCount, self?.currentTarget() == target else {
                return reply(nil)
            }
            reply(data)
        }
    }

    private func confirm(
        _ message: String, button: String, to target: TerminalForegroundJob,
        reply: @escaping @MainActor (Bool) -> Void
    ) {
        guard let window = terminal?.window, isTargetWindow(window), window.attachedSheet == nil,
            currentTarget() == target
        else { return reply(false) }
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: button).keyEquivalent = ""
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        let sheet = alert.window
        self.sheet = sheet
        alert.beginSheetModal(for: window) { [weak self, weak sheet] response in
            guard let self, let sheet, self.sheet === sheet else { return reply(false) }
            self.sheet = nil
            reply(response == .alertFirstButtonReturn && self.currentTarget() == target)
        }
    }

    private func currentTarget() -> TerminalForegroundJob? {
        guard let terminal, let window = terminal.window,
            isActive(terminal, in: window)
        else { return nil }
        return foregroundJob()
    }

    private func isActive(_ terminal: NSView, in window: NSWindow) -> Bool {
        focusedPane(in: window).map { $0 === terminal } ?? true
    }

    private func focusedPane(in window: NSWindow) -> NSView? {
        (window.windowController as? TerminalWindowController)?.terminalView
    }
}
