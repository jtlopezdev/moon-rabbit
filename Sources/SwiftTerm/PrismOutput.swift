// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Dispatch
import Synchronization

/// One serial PTY producer, one main-actor consumer. Accumulate short reads
/// into at most sixteen 64 KiB batches. One main-queue turn per batch keeps
/// the final status behind all its output, even if the window is busy.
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

    private struct Batch: Sendable {
        let origin: Origin
        var bytes: [UInt8]
    }
    private let batches = Mutex<[Batch]>([])
    private let reader = Mutex<OriginReader?>(nil)
    private let room = DispatchSemaphore(value: 16)
    private let capacity = 65_536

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
            let part = bytes.prefix(capacity)
            bytes = bytes.dropFirst(part.count)
            if append(part, origin: origin) { continue }
            // The producer holds neither the batch lock nor LocalProcess
            // locks while waiting. The main actor never waits for room.
            room.wait()
            batches.withLock { $0.append(Batch(origin: origin, bytes: Array(part))) }
            DispatchQueue.main.async { [self] in
                let batch = batches.withLock { $0.removeFirst() }
                room.signal()
                deliver(batch.bytes, batch.origin)
            }
        }
    }

    private func append(_ bytes: ArraySlice<UInt8>, origin: Origin) -> Bool {
        batches.withLock { queue in
            guard let last = queue.indices.last, queue[last].origin === origin,
                queue[last].bytes.count <= capacity - bytes.count
            else {
                return false
            }
            queue[last].bytes.append(contentsOf: bytes)
            return true
        }
    }
}
