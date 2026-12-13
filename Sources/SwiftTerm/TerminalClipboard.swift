// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm

@MainActor
final class TerminalClipboard {
    private weak var terminal: SystemAppearanceTerminalView?
    private let pasteboard: NSPasteboard
    private let isTargetWindow: @MainActor (NSWindow) -> Bool
    private let inputTargets: TerminalInputTargets
    private weak var sheet: NSWindow?
    var isActivePane: (@MainActor () -> Bool)?

    init(
        terminal: SystemAppearanceTerminalView, pasteboard: NSPasteboard,
        isTargetWindow: @escaping @MainActor (NSWindow) -> Bool,
        inputTargets: TerminalInputTargets? = nil
    ) {
        let inputTargets = inputTargets ?? terminal.inputTargets
        self.terminal = terminal
        self.pasteboard = pasteboard
        self.isTargetWindow = isTargetWindow
        self.inputTargets = inputTargets
        terminal.selectionPasteboard = pasteboard
        terminal.textPasteApproval = (
            requirements: TerminalPastePolicy.additionalApproval(for:),
            confirm: { [weak self] _, reply in
                guard let self, let target = self.currentTarget() else { return reply(false) }
                self.confirm("Paste this text?", button: "Paste", to: target, reply: reply)
            }
        )
        terminal.clipboardReadRequestHandler = { [weak self] _ in
            guard let target = inputTargets.snapshot() else { return nil }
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
        isActivePane = nil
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
            isActivePane?() == true,
            let text = String(data: content, encoding: .utf8)
        else { return }
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func confirmRead(
        from target: TerminalInputTarget, reply: @escaping @MainActor (Data?) -> Void
    ) {
        let changeCount = pasteboard.changeCount
        confirm("Let this session read the clipboard?", button: "Allow Once", to: target) {
            [weak self, pasteboard] approved in
            guard approved, pasteboard.changeCount == changeCount else {
                reply(nil)
                return
            }
            let data = pasteboard.string(forType: .string)?.data(using: .utf8)
            guard pasteboard.changeCount == changeCount, self?.currentTarget() === target else {
                return reply(nil)
            }
            reply(data)
        }
    }

    private func confirm(
        _ message: String, button: String, to target: TerminalInputTarget,
        reply: @escaping @MainActor (Bool) -> Void
    ) {
        guard let window = terminal?.window, isTargetWindow(window), window.attachedSheet == nil,
            currentTarget() === target
        else { return reply(false) }
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: button).keyEquivalent = ""
        let cancel = alert.addButton(withTitle: "Cancel")
        cancel.keyEquivalent = "\r"
        let sheet = alert.window
        self.sheet = sheet
        let escape = cancelOnEscape(cancel, in: sheet)
        alert.beginSheetModal(for: window) { [weak self, weak sheet] response in
            if let escape { NSEvent.removeMonitor(escape) }
            guard let self, let sheet, self.sheet === sheet else { return reply(false) }
            self.sheet = nil
            reply(response == .alertFirstButtonReturn && self.currentTarget() === target)
        }
    }

    // Making Cancel the Return default replaces its native Escape shortcut.
    private func cancelOnEscape(_ cancel: NSButton, in sheet: NSWindow) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak sheet, weak cancel] event in
            guard let sheet, event.window === sheet, let cancel,
                event.charactersIgnoringModifiers == "\u{1B}",
                event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift])
            else { return event }
            cancel.performClick(nil)
            return nil
        }
    }

    private func currentTarget() -> TerminalInputTarget? {
        // A standalone terminal can confirm reads. Only an owned active pane can write.
        guard terminal?.window != nil, isActivePane?() != false else { return nil }
        return inputTargets.snapshot()
    }
}
