// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Dispatch
import Synchronization

/// One serial PTY producer, one main-actor consumer. Queue each new batch
/// before returning to LocalProcess so the final status follows its output.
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
        deliver: @escaping @MainActor @Sendable ([UInt8], Origin) -> Void
    ) {
        // Snapshot the reader under its own lock. Query the process after
        // releasing it and before a later foreground group can take credit.
        let snapshot = reader.withLock { $0 }
        guard let origin = snapshot?.read() else { return }
        var bytes = slice
        while !bytes.isEmpty {
            let part = bytes.prefix(PrismOutputBuffer.batchLimit)
            switch pending.withLock({ $0.append(part, origin: origin) }) {
            case .wait:
                // Only the serial producer waits. No locks are held, and a wake
                // may free fewer bytes than this part needs. Retry the same bytes.
                room.wait()
                continue
            case .schedule:
                DispatchQueue.main.async { [self] in
                    let batch = takeNext()
                    deliver(batch.bytes, batch.origin)
                }
            case .joined: break
            }
            bytes = bytes.dropFirst(part.count)
        }
    }

    private func takeNext() -> PrismOutputBuffer.Batch {
        let (batch, wake) = pending.withLock { $0.take() }
        if wake { room.signal() }
        return batch
    }
}

/// Pending bytes and retained process watches have independent limits.
/// Even two observations of the same PID can straddle an exec.
struct PrismOutputBuffer {
    struct Batch {
        let origin: PrismOutput.Origin
        var bytes: [UInt8]
    }

    enum Admission { case joined, schedule, wait }

    static let batchLimit = 65_536
    private static let byteLimit = 1_048_576
    private static let batchCountLimit = 64
    private var batches = [Batch]()
    private var byteCount = 0
    private var waiting = false

    mutating func append(_ bytes: ArraySlice<UInt8>, origin: PrismOutput.Origin) -> Admission {
        precondition(!bytes.isEmpty && bytes.count <= Self.batchLimit)
        guard bytes.count <= Self.byteLimit - byteCount else { return pause() }
        if let last = batches.indices.last, batches[last].origin === origin,
            batches[last].bytes.count <= Self.batchLimit - bytes.count
        {
            batches[last].bytes.append(contentsOf: bytes)
            byteCount += bytes.count
            return .joined
        }
        guard batches.count < Self.batchCountLimit else { return pause() }
        batches.append(Batch(origin: origin, bytes: Array(bytes)))
        byteCount += bytes.count
        return .schedule
    }

    private mutating func pause() -> Admission {
        waiting = true
        return .wait
    }

    // Each scheduled turn owns one dequeue. Register and clear the single
    // producer's wait under the same lock so a wake cannot be lost or banked.
    mutating func take() -> (batch: Batch, wake: Bool) {
        let batch = batches.removeFirst()
        byteCount -= batch.bytes.count
        defer { waiting = false }
        return (batch, waiting)
    }
}
