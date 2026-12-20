// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import Dispatch
    import Synchronization

    /// One serial PTY producer, one main-actor consumer. Accumulate short reads
    /// into at most sixteen 64 KiB batches. One main-queue turn per batch keeps
    /// the final status behind all its output, even if the window is busy.
    final class PrismOutput: Sendable {
        private struct Batch: Sendable {
            let job: TerminalForegroundJob?
            var bytes: [UInt8]
        }
        private let batches = Mutex<[Batch]>([])
        private let sample = Mutex<(@Sendable () -> TerminalForegroundJob?)?>(nil)
        private let room = DispatchSemaphore(value: 16)
        private let capacity = 65_536

        func start(
            login: TerminalLoginShell?, read: @escaping @Sendable () -> TerminalForegroundJob?
        ) {
            sample.withLock { callback in
                callback = { [weak login] in
                    let job = read()
                    login?.observeOutput { job }
                    return job
                }
            }
        }

        func receive(
            _ slice: ArraySlice<UInt8>,
            deliver: @escaping @MainActor @Sendable ([UInt8], TerminalForegroundJob?) -> Void
        ) {
            // Snapshot the reader under its own lock. Query the process after
            // releasing it and before a later foreground group can take credit.
            let read = sample.withLock { $0 }
            let job = read?()
            var bytes = slice
            while !bytes.isEmpty {
                let part = bytes.prefix(capacity)
                bytes = bytes.dropFirst(part.count)
                if append(part, job: job) { continue }
                // The producer holds neither the batch lock nor LocalProcess
                // locks while waiting. The main actor never waits for room.
                room.wait()
                batches.withLock { $0.append(Batch(job: job, bytes: Array(part))) }
                DispatchQueue.main.async { [self] in
                    let batch = batches.withLock { $0.removeFirst() }
                    room.signal()
                    deliver(batch.bytes, batch.job)
                }
            }
        }

        private func append(_ bytes: ArraySlice<UInt8>, job: TerminalForegroundJob?) -> Bool {
            batches.withLock { queue in
                guard let last = queue.indices.last, queue[last].job == job,
                    queue[last].bytes.count <= capacity - bytes.count
                else {
                    return false
                }
                queue[last].bytes.append(contentsOf: bytes)
                return true
            }
        }
    }
#endif
