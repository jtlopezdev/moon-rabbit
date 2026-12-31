// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Synchronization

/// One admission point for keyboard input, clipboard responses and protocol replies.
/// A synchronous transport completion may enqueue again. Neither the session nor
/// the writer holds a lock during submission, completion notification or a beep.
final class PrismWriter: Sendable {
    static let byteLimit = TerminalPastePolicy.inputByteLimit
    typealias Submit = @Sendable ([UInt8], @escaping @Sendable (Bool) -> Void) -> Void

    private final class Submission: Sendable {
        let count: Int
        init(count: Int) { self.count = count }
    }

    private enum DraftFocus { case none, expecting, staged }

    private struct State {
        var pending = [UInt8]()
        var focus: DraftFocus = .none
        var active: Submission?
        var draining = false
        var closed = false
        var isIdle: Bool { active == nil && pending.isEmpty && !draining }
        var acceptsDraft: Bool { isIdle || focus == .staged }

        mutating func take() -> (Submission, [UInt8])? {
            guard active == nil, !pending.isEmpty else {
                draining = false
                return nil
            }
            let write = Submission(count: pending.count)
            active = write
            defer { pending = [] }
            return (write, pending)
        }

        mutating func close() {
            closed = true
            focus = .none
            active = nil
            pending = []
        }
    }

    private let limit: Int
    private let failed: @Sendable () -> Void
    private let submit: Submit
    private let state = Mutex(State())

    var isIdle: Bool { state.withLock { !$0.closed && $0.isIdle } }
    var acceptsDraft: Bool { state.withLock { !$0.closed && $0.acceptsDraft } }

    // Uncovering and focusing a pane can provoke cursor queries and focus
    // reports. Stage automatic replies in order during this synchronous action
    // only. Any user input ends the reservation. No lock is held across AppKit.
    @MainActor
    func withDraftFocus<T>(_ action: () -> T) -> T {
        let reserved = state.withLock { value in
            guard value.isIdle, !value.closed, value.focus == .none else { return false }
            value.focus = .expecting
            return true
        }
        guard reserved else { return action() }
        let result = action()
        let flush = state.withLock { value in
            defer { value.focus = .none }
            return value.focus == .staged
        }
        if flush { drain() }
        return result
    }

    init(
        limit: Int = PrismWriter.byteLimit, failed: @escaping @Sendable () -> Void,
        submit: @escaping Submit
    ) {
        self.limit = max(0, limit)
        self.failed = failed
        self.submit = submit
    }

    /// Reserve in the same turn as the decoder transition. Call drain after unlocking.
    func admit(_ bytes: [UInt8], idleOnly: Bool = false, automaticReply: Bool = false) -> Bool {
        state.withLock { value in
            // A share's foreground job could change while an earlier write stalls.
            guard !idleOnly || value.acceptsDraft else { return false }
            let available = limit - (value.active?.count ?? 0) - value.pending.count
            guard !value.closed, !bytes.isEmpty, bytes.count <= available else { return false }
            value.focus = automaticReply && value.focus != .none ? .staged : .none
            value.pending.append(contentsOf: bytes)
            return true
        }
    }

    func enqueue(_ bytes: [UInt8]) -> Bool {
        guard admit(bytes) else { return false }
        drain()
        return true
    }

    func close() { state.withLock { $0.close() } }

    // Only one caller pumps writes. An inline completion leaves this loop
    // responsible for the next write. An asynchronous one can take over.
    func drain() {
        let start = state.withLock { value in
            guard !value.draining, value.active == nil, !value.pending.isEmpty,
                value.focus != .staged
            else { return false }
            value.draining = true
            return true
        }
        guard start else { return }
        while let (write, bytes) = state.withLock({ $0.take() }) {
            submit(bytes) { [weak self] success in self?.finish(write, success: success) }
        }
    }

    private func finish(_ write: Submission, success: Bool) {
        let accepted = state.withLock { value in
            guard value.active === write else { return false }
            value.active = nil
            // Failure can follow partial progress. Never retry a possible prefix.
            if !success { value.close() }
            return true
        }
        guard accepted else { return }
        if success { drain() } else { failed() }
    }
}
