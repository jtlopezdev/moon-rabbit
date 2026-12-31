// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

typealias TerminalChildReaped = @Sendable () -> Bool

extension TerminalApplicationDelegate {
    var availableSheetWindow: NSWindow? {
        if let window = activeController?.window, window.canPresentSheet {
            return window
        }
        return controllers.lazy.compactMap(\.window).first(where: \.canPresentSheet)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        requestTermination { approved in sender.reply(toApplicationShouldTerminate: approved) }
    }

    // Re-evaluate the live panes on every resume. A job can change while
    // confirmation is open or while an accepted export finishes writing.
    func advanceQuit(
        approved: TerminalCloseApproval, reply: @escaping TerminalCloseConfirmation.Reply
    ) -> NSApplication.TerminateReply {
        let isWaiting = scrollbackExports.isDeferringQuit || children.isWaiting
        let protected = Set(controllers.lazy.flatMap(\.terminalPanes).compactMap(\.protectedWork))
        switch TerminalClosePolicy.quit(
            pending: pendingClosePrompt, isWaiting: isWaiting,
            protectedSessions: protected, approvedSessions: approved.current)
        {
        case .wait:
            return .terminateLater
        case .cancel:
            return .terminateCancel
        case .proceed:
            return prepareOrWait(approved: approved, reply: reply)
        case .confirm(let count):
            confirmQuit(count, protecting: protected, reply: reply)
            return .terminateLater
        }
    }

    private func confirmQuit(
        _ count: Int, protecting work: Set<TerminalProtectedWork>,
        reply: @escaping TerminalCloseConfirmation.Reply
    ) {
        let approval = TerminalCloseApproval(work)
        let failures = scrollbackExports.failedWriteCount
        closeConfirmation.ask(.quit(count), in: availableSheetWindow) { [weak self] approved in
            guard let self, approved, scrollbackExports.failedWriteCount == failures else {
                return reply(false)
            }
            resumeQuit(approved: approval, reply: reply)
        }
    }

    private func prepareOrWait(
        approved: TerminalCloseApproval, reply: @escaping TerminalCloseConfirmation.Reply
    ) -> NSApplication.TerminateReply {
        let deferred = scrollbackExports.deferQuitIfWriting { [weak self] saved in
            guard let self, saved else { return reply(false) }
            resumeQuit(approved: approved, reply: reply)
        }
        if deferred { return .terminateLater }
        beginClosingChildren()
        return children.waitIfNeeded(reply) ? .terminateLater : .terminateNow
    }

    private func resumeQuit(
        approved: TerminalCloseApproval, reply: @escaping TerminalCloseConfirmation.Reply
    ) {
        let decision = advanceQuit(approved: approved, reply: reply)
        if decision != .terminateLater { reply(decision == .terminateNow) }
    }
}

@MainActor
final class TerminalChildShutdowns {
    private var pending: [TerminalChildReaped] = []
    private var timer: Timer?
    var isWaiting: Bool { timer != nil }

    isolated deinit { timer?.invalidate() }

    func track(_ reaped: @escaping TerminalChildReaped) {
        pending.removeAll { $0() }
        if !reaped() { pending.append(reaped) }
    }

    func waitIfNeeded(_ reply: @escaping TerminalCloseConfirmation.Reply) -> Bool {
        pending.removeAll { $0() }
        guard !pending.isEmpty else { return false }
        let deadline = ContinuousClock.now + .seconds(2)
        let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pending.removeAll { $0() }
                guard self.pending.isEmpty || ContinuousClock.now >= deadline else { return }
                self.timer?.invalidate()
                self.timer = nil
                reply(self.pending.isEmpty)
            }
        }
        self.timer = timer
        // AppKit switches to modal-panel mode while a quit reply is pending.
        RunLoop.main.add(timer, forMode: .default)
        RunLoop.main.add(timer, forMode: .modalPanel)
        return true
    }
}
