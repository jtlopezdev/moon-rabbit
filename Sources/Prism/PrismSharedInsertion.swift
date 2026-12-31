// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismSession {
    func withDraftFocus<T>(_ action: () -> T) -> T { writer.withDraftFocus(action) }

    func watchDraftJob() -> (@MainActor () -> Bool)? {
        guard isRunning, let job = process.foregroundJob(), !job.isShell,
            let origin = output.generation(for: job), origin.isCurrent
        else { return nil }
        return { [weak self] in
            guard let self, isRunning else { return false }
            return output.generation(for: process.foregroundJob()) === origin && origin.isCurrent
        }
    }

    func draftIssue(for text: String) -> DraftInsertionIssue? {
        if let issue = destination.issue { return issue }
        if case .failure(let issue) = paste(text) { return issue }
        return nil
    }

    private func paste(_ text: String) -> Result<[UInt8], DraftInsertionIssue> {
        DraftDestination.paste(
            text, controls: process.terminalControlBytesForPaste(), limit: PrismWriter.byteLimit)
    }

    private var destination: DraftDestination {
        let window = terminal.window
        let focused = window?.firstResponder === terminal && window?.attachedSheet == nil
        return DraftDestination(
            current: isRunning, live: !isScrolledBack, bracketed: bracketedPaste,
            idle: writer.acceptsDraft, focused: focused && isActivePane?() == true,
            composing: terminal.composition.hasMarkedText())
    }

    func prepareSharedInsertion() -> (@MainActor (String) -> Bool)? {
        guard let window = terminal.window, let current = watchDraftJob(),
            let target = sharedInsertionTarget, current()
        else { return nil }
        let revision = terminal.composition.revision
        let input = inputRevision
        return { [weak self, weak window] text in
            guard let self, let window, terminal.window === window,
                terminal.composition.revision == revision, inputRevision == input,
                case .success(let bytes) = paste(text),
                sharedInsertionTarget === target, current()
            else { return false }
            // The live decoder checks history, bracketed mode and writer
            // capacity again together, in the input admission critical section.
            return send(input: .bytes(bytes), bracketed: true, idleOnly: true)
        }
    }

    private var sharedInsertionTarget: TerminalInputTarget? {
        guard destination.issue == nil, let job = process.foregroundJob(), !job.isShell,
            let target = targets.snapshot(), target.matches(job)
        else { return nil }
        return target
    }
}
