import AppKit
import Darwin
import SwiftTerm

@MainActor
final class TerminalClipboard {
    private struct Target: Equatable {
        let shell: pid_t
        let foreground: pid_t
    }

    private weak var terminal: LocalProcessTerminalView?
    private let pasteboard: NSPasteboard
    private let isTargetWindow: @MainActor (NSWindow) -> Bool
    private var sessionID: UUID?
    private weak var sheet: NSWindow?

    init(
        terminal: LocalProcessTerminalView, pasteboard: NSPasteboard,
        isTargetWindow: @escaping @MainActor (NSWindow) -> Bool
    ) {
        self.terminal = terminal
        self.pasteboard = pasteboard
        self.isTargetWindow = isTargetWindow
        terminal.selectionPasteboard = pasteboard
        deactivate()
    }

    func activate() {
        let sessionID = UUID()
        self.sessionID = sessionID
        terminal?.unsafeTextPasteHandler = { [weak self] _, reply in
            self?.confirmPaste(sessionID: sessionID, reply: reply)
        }
        terminal?.clipboardReadRequestHandler = { [weak self] _, reply in
            self?.confirmRead(sessionID: sessionID, reply: reply)
        }
        terminal?.clipboardWriteHandler = { [weak self] content in
            self?.write(content, sessionID: sessionID)
        }
    }

    func deactivate() {
        sessionID = nil
        terminal?.unsafeTextPasteHandler = { _, reply in reply(false) }
        terminal?.clipboardReadRequestHandler = { _, reply in reply(nil) }
        terminal?.clipboardWriteHandler = { _ in }
        guard let sheet else { return }
        self.sheet = nil
        sheet.sheetParent?.endSheet(sheet, returnCode: .alertSecondButtonReturn)
    }

    private func write(_ content: Data, sessionID: UUID) {
        guard self.sessionID == sessionID, let terminal, let process = terminal.process,
            process.running, process.shellPid > 0,
            let window = terminal.window, isTargetWindow(window),
            focusedPane(in: window) === terminal,
            let text = String(data: content, encoding: .utf8)
        else { return }
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func confirmPaste(sessionID: UUID, reply: @escaping @MainActor (Bool) -> Void) {
        confirm("Paste this text?", button: "Paste", sessionID: sessionID, reply: reply)
    }

    private func confirmRead(sessionID: UUID, reply: @escaping @MainActor (Data?) -> Void) {
        let changeCount = pasteboard.changeCount
        confirm("Let this session read the clipboard?", button: "Allow Once", sessionID: sessionID)
        {
            [pasteboard] approved in
            guard approved, pasteboard.changeCount == changeCount else {
                reply(nil)
                return
            }
            reply(pasteboard.string(forType: .string)?.data(using: .utf8))
        }
    }

    private func confirm(
        _ message: String, button: String, sessionID: UUID,
        reply: @escaping @MainActor (Bool) -> Void
    ) {
        guard let window = terminal?.window, isTargetWindow(window), window.attachedSheet == nil,
            let target = currentTarget(sessionID: sessionID)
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
            reply(
                response == .alertFirstButtonReturn
                    && self.currentTarget(sessionID: sessionID) == target)
        }
    }

    private func currentTarget(sessionID: UUID) -> Target? {
        guard self.sessionID == sessionID, let terminal, let process = terminal.process,
            process.running, let window = terminal.window,
            isActive(terminal, in: window),
            let foreground = process.foregroundProcessGroup()
        else { return nil }
        let shell = process.shellPid
        guard shell > 0 else { return nil }
        return Target(shell: shell, foreground: foreground)
    }

    private func isActive(_ terminal: NSView, in window: NSWindow) -> Bool {
        focusedPane(in: window).map { $0 === terminal } ?? true
    }

    private func focusedPane(in window: NSWindow) -> NSView? {
        (window.windowController as? TerminalWindowController)?.terminalView
    }
}
