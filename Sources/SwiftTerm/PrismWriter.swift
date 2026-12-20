// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import Dispatch
    import SwiftTerm

    /// One serial admission point for both keystrokes and terminal replies.
    @MainActor
    final class PrismWriter {
        typealias Submit = @MainActor ([UInt8], @escaping @MainActor (Bool) -> Void) -> Void

        private final class Submission {
            let count: Int
            init(count: Int) { self.count = count }
        }

        private let limit: Int
        private let failed: @MainActor () -> Void
        private let submit: Submit
        private var pending = [UInt8]()
        private var active: Submission?
        private var draining = false
        private var closed = false

        convenience init(process: LocalProcess, failed: @escaping @MainActor () -> Void) {
            self.init(failed: failed) { bytes, complete in
                let count = bytes.count
                process.send(data: bytes[...]) { result in
                    let sent = (try? result.get()) == count
                    DispatchQueue.main.async { complete(sent) }
                }
            }
        }

        init(
            limit: Int = 1_048_576, failed: @escaping @MainActor () -> Void,
            submit: @escaping Submit
        ) {
            self.limit = max(0, limit)
            self.failed = failed
            self.submit = submit
        }

        /// True means the entire input was admitted. Only a transport
        /// completion can confirm a write, and the child may never read it.
        func enqueue(_ bytes: [UInt8]) -> Bool {
            let available = limit - (active?.count ?? 0) - pending.count
            guard !closed, !bytes.isEmpty, bytes.count <= available else { return false }
            pending.append(contentsOf: bytes)
            drain()
            return true
        }

        func close() {
            closed = true
            active = nil
            pending = []
        }

        // Inline callbacks may enqueue or complete work. Leave the next
        // submission to this loop so synchronous completions never recurse.
        private func drain() {
            guard !draining else { return }
            draining = true
            defer { draining = false }
            while active == nil && !pending.isEmpty {
                let bytes = pending
                pending = []
                let write = Submission(count: bytes.count)
                active = write
                submit(bytes) { [weak self] success in self?.finish(write, success: success) }
            }
        }

        private func finish(_ write: Submission, success: Bool) {
            guard active === write else { return }
            active = nil
            if success {
                drain()
            } else {
                // Failure can follow partial progress. Retrying would duplicate input.
                close()
                failed()
            }
        }
    }
#endif
