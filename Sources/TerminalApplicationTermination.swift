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
}

@MainActor
final class TerminalApplicationTermination {
    private struct Request {
        let protectedSessions: @MainActor () -> Set<TerminalProtectedWork>
        let sheetWindow: @MainActor () -> NSWindow?
        let prepare: @MainActor () -> Void
        let reply: TerminalCloseConfirmation.Reply
    }

    private let confirmation: TerminalCloseConfirmation
    private let children = TerminalChildShutdowns()
    let exports = TerminalScrollbackExports()

    init(confirmation: TerminalCloseConfirmation) {
        self.confirmation = confirmation
    }

    func track(_ reaped: @escaping TerminalChildReaped) { children.track(reaped) }

    func request(
        protectedSessions: @escaping @MainActor () -> Set<TerminalProtectedWork>,
        in sheetWindow: @escaping @MainActor () -> NSWindow?,
        prepare: @escaping @MainActor () -> Void, reply: @escaping TerminalCloseConfirmation.Reply
    ) -> NSApplication.TerminateReply {
        let request = Request(
            protectedSessions: protectedSessions, sheetWindow: sheetWindow, prepare: prepare,
            reply: reply)
        return advance(request, approved: .init())
    }

    private func advance(
        _ request: Request, approved: TerminalCloseApproval
    ) -> NSApplication.TerminateReply {
        let isWaiting = exports.isDeferringQuit || children.isWaiting
        let protected = request.protectedSessions()
        switch TerminalClosePolicy.quit(
            pending: confirmation.pendingPrompt, isWaiting: isWaiting,
            protectedSessions: protected, approvedSessions: approved.current)
        {
        case .wait:
            return .terminateLater
        case .cancel:
            return .terminateCancel
        case .proceed:
            return prepareOrWait(request, approved: approved)
        case .confirm(let count):
            confirm(count, for: request, approving: protected)
            return .terminateLater
        }
    }

    private func confirm(
        _ count: Int, for request: Request, approving protected: Set<TerminalProtectedWork>
    ) {
        let approval = TerminalCloseApproval(protected)
        let failures = exports.failedWriteCount
        confirmation.ask(.quit(count), in: request.sheetWindow()) { [weak self] approved in
            guard let self, approved, exports.failedWriteCount == failures else {
                return request.reply(false)
            }
            resume(request, approved: approval)
        }
    }

    private func prepareOrWait(
        _ request: Request, approved: TerminalCloseApproval
    ) -> NSApplication.TerminateReply {
        if exports.deferQuitIfWriting({ [weak self] saved in
            guard let self, saved else { return request.reply(false) }
            resume(request, approved: approved)
        }) {
            return .terminateLater
        }
        request.prepare()
        return children.waitIfNeeded(request.reply) ? .terminateLater : .terminateNow
    }

    private func resume(_ request: Request, approved: TerminalCloseApproval) {
        let decision = advance(request, approved: approved)
        if decision != .terminateLater { request.reply(decision == .terminateNow) }
    }
}

@MainActor
func protectedQuitWork(in controllers: [TerminalWindowController]) -> Set<TerminalProtectedWork> {
    Set(controllers.lazy.flatMap(\.terminalPanes).compactMap(\.protectedWork))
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
