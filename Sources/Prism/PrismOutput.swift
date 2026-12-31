// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Dispatch
import Synchronization

/// Sample the foreground on the serial PTY queue. Queue each record with
/// the evidence needed when the main actor applies it.
final class PrismOutput: Sendable {
    // Preserve the observed image across the main-queue delay. This watch is
    // independent of pending user input. Sampling output must never revoke a drop.
    final class Origin: Sendable {
        let job: TerminalForegroundJob?
        private let watch: TerminalProcessWatch?

        init(_ job: TerminalForegroundJob?) {
            self.job = job
            watch = job.flatMap { TerminalProcessWatch(pid: $0.leaderPID) }
        }

        var isCurrent: Bool { watch?.isCurrent == true }
    }

    // Passing a bare closure through Mutex.withLock's inout parameter can
    // wrap it in another pair of calling convention thunks on every read.
    private struct Receiver: Sendable {
        let deliver: Delivery
        let read: @Sendable () -> Origin
        let observe: @Sendable (TerminalForegroundJob?) -> Origin
    }

    private let pending = Mutex(PrismOutputBuffer())
    private let reader = Mutex<Receiver?>(nil)
    private let room = DispatchSemaphore(value: 0)

    typealias Delivery = @MainActor @Sendable (PrismRecord) -> Void

    func start(
        login: TerminalLoginShell?, read: @escaping @Sendable () -> TerminalForegroundJob?,
        deliver: @escaping Delivery
    ) {
        let previous = Mutex<Origin?>(nil)
        let observe: @Sendable (TerminalForegroundJob?) -> Origin = { job in
            previous.withLock { last in
                if let last, last.job == job, job == nil || last.isCurrent { return last }
                let next = Origin(job)
                last = next
                return next
            }
        }
        let sample: @Sendable () -> Origin = { [weak login] in
            let job = read()
            login?.observeOutput { job }
            return observe(job)
        }
        replaceReceiver(Receiver(deliver: deliver, read: sample, observe: observe))
    }

    /// Share the observed generation with explicit draft choices. An observed
    /// intervening job retires the old choice even if its group returns. A
    /// menu check must never count as output from the login shell.
    func generation(for job: TerminalForegroundJob?) -> Origin? {
        let snapshot = reader.withLock { $0 }
        return snapshot?.observe(job)
    }

    func stop() { replaceReceiver(nil) }

    private func replaceReceiver(_ next: Receiver?) {
        // A capture may call stop from deinit. Retire outside the lock.
        var retired = next
        reader.withLock { swap(&$0, &retired) }
    }

    func receive(
        _ slice: ArraySlice<UInt8>,
        consume: (ArraySlice<UInt8>, Origin) -> [PrismRecord]
    ) {
        // Observing the process may call stop(). Never hold the reader lock here.
        guard let snapshot = reader.withLock({ $0 }) else { return }
        let origin = snapshot.read()
        var bytes = slice
        while !bytes.isEmpty {
            let part = bytes.prefix(PrismOutputBuffer.batchLimit)
            for record in consume(part, origin) {
                guard publish(record, deliver: snapshot.deliver) else { return }
            }
            bytes = bytes.dropFirst(part.count)
        }
    }

    private func publish(
        _ record: PrismRecord, deliver: @escaping Delivery
    ) -> Bool {
        while true {
            switch pending.withLock({ $0.append(record) }) {
            case .wait:
                // Only the serial producer waits, with no session or writer lock.
                room.wait()
            case .schedule:
                schedule(deliver)
                return true
            case .joined: return true
            case .closed: return false
            }
        }
    }

    private static let recordsPerTurn = 16

    private func schedule(_ deliver: @escaping Delivery) {
        DispatchQueue.main.async { [self] in drain(deliver) }
    }

    // A single chain of bounded turns lets pending drawing, input and
    // notification work run between bursts. No locks across callbacks.
    @MainActor
    private func drain(_ deliver: @escaping Delivery) {
        for _ in 0..<Self.recordsPerTurn {
            guard let next = pending.withLock({ $0.take() }) else {
                let finish = ending
                ending = nil
                finish?()
                return
            }
            if next.wake { room.signal() }
            deliver(next.record)
        }
        schedule(deliver)
    }

    @MainActor private var ending: (@MainActor () -> Void)?

    // The serial transport submits one ending after its final read. An
    // explicit close discards the remaining records but still owes the exit.
    func afterDelivery(_ finish: @escaping @MainActor @Sendable () -> Void) {
        DispatchQueue.main.async { [self] in
            if pending.withLock({ $0.scheduled }) { ending = finish } else { finish() }
        }
    }

    func close() {
        stop()
        if pending.withLock({ $0.close() }) { room.signal() }
    }

    // A pending draw reads the latest state. Reset before taking that snapshot
    // so a concurrent update cannot be stranded until the next PTY read.
    private let drawScheduled = Mutex(false)

    func invalidate(_ draw: @escaping @MainActor @Sendable () -> Void) {
        let needsDraw = drawScheduled.withLock { value in
            defer { value = true }
            return !value
        }
        if needsDraw {
            DispatchQueue.main.async { [self] in
                drawScheduled.withLock { $0 = false }
                draw()
            }
        }
    }
}

extension PrismSession {
    nonisolated func pendingDraw() -> @MainActor @Sendable () -> Void {
        { [weak self] in self?.render() }
    }
}
