// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

import class SwiftTerm.LocalProcess

extension PrismSession: TerminalSharedInsertion {
    func prepareSharedInsertion() -> (@MainActor (String) -> Bool)? {
        guard let target = sharedInsertionTarget, let window = terminal.window else { return nil }
        return { [weak self, weak window] text in
            guard let self, let window, terminal.window === window,
                text.utf8.count <= PrismWriter.byteLimit,
                let controls = process.terminalControlBytesForPaste(),
                let paste = TerminalPastePolicy.prepare(text, bracketed: true, controls: controls),
                !paste.needsApproval, paste.bytes.count <= PrismWriter.byteLimit,
                sharedInsertionTarget === target
            else { return false }
            // The live decoder checks bracketed mode again at writer admission.
            return send(.bytes(paste.bytes), bracketed: true, idleOnly: true)
        }
    }

    private var sharedInsertionTarget: TerminalInputTarget? {
        guard isRunning, !isScrolledBack, isActivePane?() == true, let window = terminal.window,
            window.firstResponder === terminal, window.attachedSheet == nil, bracketedPaste,
            let job = process.foregroundJob(), !job.isShell,
            let target = targets.snapshot(), target.matches(job)
        else { return nil }
        return target
    }
}
