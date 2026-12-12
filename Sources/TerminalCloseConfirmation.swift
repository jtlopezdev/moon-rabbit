// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

// A process can exec again without changing any group IDs. Keep these watches
// only for the lifetime of the decision, including an accepted export.
struct TerminalCloseApproval {
    private let entries: [(work: TerminalProtectedWork, watch: TerminalProcessWatch?)]

    init(_ protected: Set<TerminalProtectedWork> = []) {
        entries = protected.map { work in
            let watch = work.activity.job.flatMap { TerminalProcessWatch(pid: $0.leaderPID) }
            return (work, watch)
        }
    }

    var current: Set<TerminalProtectedWork> {
        // A pipeline can outlive its leader. Fall back to the observed groups
        // when no leader could be watched, so the user can still close it.
        Set(entries.compactMap { $0.watch?.isCurrent == false ? nil : $0.work })
    }
}

@MainActor
final class TerminalCloseConfirmation {
    typealias Reply = @MainActor (Bool) -> Void
    typealias Presenter = @MainActor (TerminalClosePrompt, NSWindow?, @escaping Reply) -> Void

    private struct Request {
        let id = UUID()
        let prompt: TerminalClosePrompt
    }

    private let present: Presenter
    private var pending: Request?
    var pendingPrompt: TerminalClosePrompt? { pending?.prompt }

    init(present: @escaping Presenter = TerminalCloseConfirmation.presentAlert) {
        self.present = present
    }

    func permitsClose(
        of panes: [TerminalPane], in window: NSWindow, prompt: TerminalClosePrompt,
        approved: TerminalCloseApproval = .init(), onApproval: @escaping @MainActor () -> Void
    ) -> Bool {
        let work = Set(panes.lazy.compactMap(\.protectedWork))
        guard !work.isSubset(of: approved.current) else { return true }
        let approval = TerminalCloseApproval(work)
        ask(prompt, in: window) { [weak self, weak window] accepted in
            guard accepted, let self, let window else { return }
            if permitsClose(
                of: panes, in: window, prompt: prompt, approved: approval, onApproval: onApproval)
            {
                onApproval()
            }
        }
        return false
    }

    func ask(_ prompt: TerminalClosePrompt, in window: NSWindow?, reply: @escaping Reply) {
        guard pending == nil, window?.canPresentSheet != false else { return }
        let request = Request(prompt: prompt)
        pending = request
        present(prompt, window) { [weak self] approved in
            guard let self, self.pending?.id == request.id else { return }
            self.pending = nil
            reply(approved)
        }
    }

    static func presentAlert(
        _ prompt: TerminalClosePrompt, in window: NSWindow?, reply: @escaping Reply
    ) {
        let alert = makeAlert(for: prompt)
        if let window {
            alert.beginSheetModal(for: window) { response in
                // AppKit still has this sheet attached in its completion.
                // A new job may require a new sheet on the same window.
                RunLoop.main.perform(inModes: [.default, .modalPanel]) {
                    MainActor.assumeIsolated { reply(response == .alertSecondButtonReturn) }
                }
            }
        } else {
            // Let applicationShouldTerminate return .terminateLater before
            // running the alert or sending a decision back to AppKit.
            RunLoop.main.perform(inModes: [.default, .modalPanel]) {
                MainActor.assumeIsolated {
                    alert.window.makeKeyAndOrderFront(nil)
                    reply(alert.runModal() == .alertSecondButtonReturn)
                }
            }
        }
    }

    private static func makeAlert(for prompt: TerminalClosePrompt) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        let cancel = alert.addButton(withTitle: "Cancel")
        cancel.keyEquivalent = "\u{1B}"
        let content = alertContent(for: prompt)
        alert.messageText = content.title
        alert.informativeText = content.detail
        alert.addButton(withTitle: content.button).hasDestructiveAction = true
        return alert
    }

    private static func alertContent(for prompt: TerminalClosePrompt)
        -> (title: String, detail: String, button: String)
    {
        switch prompt {
        case .close:
            ("Close this terminal?", "A command may still be running in this session.", "Close")
        case .closePane:
            ("Close this pane?", "A command may still be running in this pane.", "Close")
        case .closeTab:
            ("Close both panes?", "Commands may still be running in this tab.", "Close")
        case .quit(let count):
            (
                "Quit Moon Rabbit?",
                count == 1
                    ? "A command may still be running in one session."
                    : "Commands may still be running in \(count) sessions.",
                "Quit"
            )
        }
    }
}

extension NSWindow {
    var canPresentSheet: Bool {
        isVisible && !isMiniaturized && attachedSheet == nil
    }
}

extension NSAlert {
    @MainActor
    func present(in owner: NSWindow?) {
        if let owner, owner.isVisible {
            beginSheetModal(for: owner, completionHandler: nil)
        } else {
            // Establish the alert as the focus target before entering AppKit’s modal loop.
            window.makeKeyAndOrderFront(nil)
            _ = runModal()
        }
    }
}
