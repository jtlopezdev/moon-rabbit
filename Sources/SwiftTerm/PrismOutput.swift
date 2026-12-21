// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Dispatch
import Synchronization

/// Sample the foreground on the serial PTY queue. Only host effects need
/// their observation retained across a main-queue delay.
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
    private struct OriginReader: Sendable {
        let read: @Sendable () -> Origin
    }

    private let pending = Mutex(PrismOutputBuffer())
    private let reader = Mutex<OriginReader?>(nil)
    private let room = DispatchSemaphore(value: 0)

    func start(
        login: TerminalLoginShell?, read: @escaping @Sendable () -> TerminalForegroundJob?
    ) {
        let previous = Mutex<Origin?>(nil)
        let nextReader = OriginReader { [weak login] in
            let job = read()
            login?.observeOutput { job }
            // Reuse the same watch until the foreground job changes or execs.
            return previous.withLock { last in
                if let last, last.job == job, job == nil || last.isCurrent { return last }
                let next = Origin(job)
                last = next
                return next
            }
        }
        reader.withLock { $0 = nextReader }
    }

    func stop() {
        reader.withLock { $0 = nil }
    }

    func receive(
        _ slice: ArraySlice<UInt8>,
        consume: (ArraySlice<UInt8>) -> [PrismEffect],
        deliver: @escaping @MainActor @Sendable ([PrismEffect], Origin) -> Void
    ) {
        // Observing the process may call stop(). Never hold the reader lock here.
        let snapshot = reader.withLock { $0 }
        guard let origin = snapshot?.read() else { return }
        var bytes = slice
        while !bytes.isEmpty {
            let part = bytes.prefix(PrismOutputBuffer.batchLimit)
            let effects = consume(part)
            for effect in effects {
                guard publish(effect, origin: origin, deliver: deliver) else { return }
            }
            bytes = bytes.dropFirst(part.count)
        }
    }

    private func publish(
        _ effect: PrismEffect, origin: Origin,
        deliver: @escaping @MainActor @Sendable ([PrismEffect], Origin) -> Void
    ) -> Bool {
        while true {
            switch pending.withLock({ $0.append(effect, origin: origin) }) {
            case .wait:
                // Only the serial producer waits, with no session or writer lock.
                room.wait()
            case .schedule:
                DispatchQueue.main.async { [self] in
                    deliverNext(deliver)
                }
                return true
            case .joined: return true
            case .closed: return false
            }
        }
    }

    @MainActor
    private func deliverNext(_ deliver: ([PrismEffect], Origin) -> Void) {
        // Closing the pane cancels scheduled turns and releases their watches.
        guard let (batch, wake) = pending.withLock({ $0.closed ? nil : $0.take() }) else { return }
        if wake { room.signal() }
        deliver(batch.effects, batch.origin)
    }

    func close() {
        stop()
        if pending.withLock({ $0.close() }) { room.signal() }
    }

    // A pending draw reads the latest state. Reset before taking that snapshot
    // so a concurrent update cannot be stranded until the next PTY read.
    private let scheduled = Mutex(false)

    func invalidate(_ draw: @escaping @MainActor @Sendable () -> Void) {
        let needsDraw = scheduled.withLock { value in
            defer { value = true }
            return !value
        }
        if needsDraw {
            DispatchQueue.main.async { [self] in
                scheduled.withLock { $0 = false }
                draw()
            }
        }
    }
}

enum PrismEffect: Sendable, Equatable {
    case title(String)
    case report(PrismReport)
    case bell
    case refused

    // Charge at least one record even for a tiny or empty report. The parser
    // bounds each individual string well below the 64 KiB batch limit.
    var cost: Int {
        switch self {
        case .title(let text), .report(.text(_, let text)): max(64, text.utf8.count)
        case .report(.kittyNotification(let bytes)): max(64, bytes.count)
        case .bell, .refused: 64
        }
    }
}

/// Only ordered host effects consume space. Printed text already lives in
/// Moon Prism. Never combine two process observations across an exec.
struct PrismOutputBuffer {
    struct Batch {
        let origin: PrismOutput.Origin
        var effects: [PrismEffect]
        var cost: Int
    }

    enum Admission { case joined, schedule, wait, closed }

    static let batchLimit = 65_536
    private static let byteLimit = 1_048_576
    private static let batchCountLimit = 64
    private var batches = [Batch]()
    private var byteCount = 0
    private var waiting = false
    private(set) var closed = false

    mutating func append(_ effect: PrismEffect, origin: PrismOutput.Origin) -> Admission {
        guard !closed else { return .closed }
        let cost = effect.cost
        precondition(cost <= Self.batchLimit)
        guard cost <= Self.byteLimit - byteCount else { return pause() }
        if let last = batches.indices.last, batches[last].origin === origin,
            batches[last].cost <= Self.batchLimit - cost
        {
            batches[last].effects.append(effect)
            batches[last].cost += cost
            byteCount += cost
            return .joined
        }
        guard batches.count < Self.batchCountLimit else { return pause() }
        batches.append(Batch(origin: origin, effects: [effect], cost: cost))
        byteCount += cost
        return .schedule
    }

    private mutating func pause() -> Admission {
        waiting = true
        return .wait
    }

    mutating func close() -> Bool {
        closed = true
        batches.removeAll()
        byteCount = 0
        defer { waiting = false }
        return waiting
    }

    // Each scheduled turn owns one dequeue. Register and clear the single
    // producer's wait under the same lock so a wake cannot be lost or banked.
    mutating func take() -> (batch: Batch, wake: Bool) {
        let batch = batches.removeFirst()
        byteCount -= batch.cost
        defer { waiting = false }
        return (batch, waiting)
    }
}
