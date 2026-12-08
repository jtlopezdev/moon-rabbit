// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

typealias TerminalChildReaped = @Sendable () -> Bool

extension TerminalApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        requestTermination { approved in sender.reply(toApplicationShouldTerminate: approved) }
    }
}

@MainActor
final class TerminalApplicationTermination {
    private typealias Reply = TerminalCloseConfirmation.Reply
    private let confirmation: TerminalCloseConfirmation
    private let children = TerminalChildShutdowns()
    let exports = TerminalScrollbackExports()

    init(confirmation: TerminalCloseConfirmation) {
        self.confirmation = confirmation
    }

    func track(_ reaped: @escaping TerminalChildReaped) { children.track(reaped) }

    func request(
        protectedSessions: Int, in window: NSWindow?, prepare: @escaping @MainActor () -> Void,
        reply: @escaping TerminalCloseConfirmation.Reply
    ) -> NSApplication.TerminateReply {
        let isWaiting = exports.isDeferringQuit || children.isWaiting
        switch TerminalClosePolicy.quit(
            pending: confirmation.pendingPrompt, isWaiting: isWaiting,
            protectedSessions: protectedSessions)
        {
        case .wait:
            return .terminateLater
        case .cancel:
            return .terminateCancel
        case .proceed:
            return prepareOrWait(prepare, reply: reply)
        case .confirm(let count):
            confirm(count, in: window, prepare: prepare, reply: reply)
            return .terminateLater
        }
    }

    private func confirm(
        _ count: Int, in window: NSWindow?, prepare: @escaping @MainActor () -> Void,
        reply: @escaping Reply
    ) {
        let failures = exports.failedWriteCount
        confirmation.ask(.quit(count), in: window) { [weak self] approved in
            guard let self, approved, exports.failedWriteCount == failures else {
                return reply(false)
            }
            if prepareOrWait(prepare, reply: reply) == .terminateNow { reply(true) }
        }
    }

    private func prepareOrWait(
        _ prepare: @escaping @MainActor () -> Void, reply: @escaping Reply
    ) -> NSApplication.TerminateReply {
        if exports.deferQuitIfWriting({ [weak self] saved in
            guard let self, saved else { return reply(false) }
            if closeAndWait(prepare, reply: reply) == .terminateNow { reply(true) }
        }) {
            return .terminateLater
        }
        return closeAndWait(prepare, reply: reply)
    }

    private func closeAndWait(
        _ prepare: @MainActor () -> Void, reply: @escaping Reply
    ) -> NSApplication.TerminateReply {
        prepare()
        return children.waitIfNeeded(reply) ? .terminateLater : .terminateNow
    }
}

@MainActor
private final class TerminalChildShutdowns {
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
