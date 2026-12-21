// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

import class SwiftTerm.LocalProcess

/// Consent belongs to this pane and this recipient. A pending sheet never
/// holds up parsing or automatic replies to independent terminal queries.
@MainActor
final class PrismClipboard {
    private weak var session: PrismSession?
    private weak var sheet: NSWindow?
    private let isTargetWindow: @MainActor (NSWindow) -> Bool
    private let present: TerminalAlertPresenter

    init(
        session: PrismSession,
        present: @escaping TerminalAlertPresenter = presentTerminalAlert,
        isTargetWindow: @escaping @MainActor (NSWindow) -> Bool = { $0.isKeyWindow }
    ) {
        self.session = session
        self.present = present
        self.isTargetWindow = isTargetWindow
    }

    func deactivate() {
        session = nil
        guard let sheet else { return }
        self.sheet = nil
        sheet.sheetParent?.endSheet(sheet, returnCode: .alertSecondButtonReturn)
    }

    @discardableResult
    func paste(_ text: String) -> Bool {
        guard let session, session.isRunning, session.isActivePane?() != false else { return false }
        let bracketed = session.bracketedPaste
        guard text.utf8.count <= PrismWriter.byteLimit,
            let controls = session.process.terminalControlBytesForPaste(),
            let paste = TerminalPastePolicy.prepare(
                text, bracketed: bracketed, controls: controls)
        else {
            NSSound.beep()
            return false
        }
        guard paste.needsApproval else { return session.send(paste.bytes, bracketed: bracketed) }
        guard let target = session.targets.snapshot() else { return false }
        confirm("Paste this text?", button: "Paste", target: target) { session in
            guard !session.bracketedPaste,
                let current = session.process.terminalControlBytesForPaste(),
                current.isDisjoint(with: paste.bytes)
            else { return }
            session.send(paste.bytes, bracketed: bracketed)
        }
        return false
    }

    func receive(
        _ text: String, origin: PrismOutput.Origin,
        reply: @escaping @MainActor ([UInt8]) -> Void
    ) {
        guard let request = TerminalClipboardRequest(text), let session, session.isRunning,
            session.isActivePane?() == true, let window = session.terminal.window,
            isTargetWindow(window), window.attachedSheet == nil,
            let target = session.targets.snapshot(), target.matches(origin.job), origin.isCurrent
        else { return }
        let board = session.terminal.clipboard
        switch request {
        case .read(let selection):
            read(board, selection: selection, target: target, reply: reply)
        case .write(let value):
            board.clearContents()
            board.setString(value, forType: .string)
        }
    }

    private func read(
        _ board: NSPasteboard, selection: String, target: TerminalInputTarget,
        reply: @escaping @MainActor ([UInt8]) -> Void
    ) {
        let count = board.changeCount
        confirm("Let this session read the clipboard?", button: "Allow Once", target: target) {
            session in
            guard let window = session.terminal.window,
                session.terminal.clipboard === board, board.changeCount == count,
                let text = board.string(forType: .string),
                let bytes = Self.response(to: selection, with: text)
            else { return }
            // A lazy owner can run callbacks while supplying the representation.
            guard board.changeCount == count, session.terminal.clipboard === board,
                session.terminal.window === window, session.isRunning,
                session.isActivePane?() == true,
                session.targets.snapshot() === target
            else { return }
            reply(bytes)
        }
    }

    static func response(to selection: String, with text: String) -> [UInt8]? {
        // Bound the complete frame before allocating a base64 representation.
        let prefix = "\u{1b}]52;\(selection);"
        let suffix = "\u{1b}\\"
        let available = PrismWriter.byteLimit - prefix.utf8.count - suffix.utf8.count
        guard text.utf8.count <= available / 4 * 3 else { return nil }
        return Array((prefix + Data(text.utf8).base64EncodedString() + suffix).utf8)
    }

    private func confirm(
        _ message: String, button: String, target: TerminalInputTarget,
        approved: @escaping @MainActor (PrismSession) -> Void
    ) {
        guard let session, let window = session.terminal.window, isTargetWindow(window),
            window.attachedSheet == nil, sheet == nil, session.targets.snapshot() === target
        else { return }
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: button).keyEquivalent = ""
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        let sheet = alert.window
        self.sheet = sheet
        present(alert, window, .alertSecondButtonReturn) {
            [weak self, weak sheet, weak window] response in
            guard let self, let sheet, self.sheet === sheet else { return }
            self.sheet = nil
            guard response == .alertFirstButtonReturn, let session = self.session,
                let window, session.terminal.window === window, session.isRunning,
                session.isActivePane?() == true, session.targets.snapshot() === target
            else { return }
            approved(session)
        }
    }
}
