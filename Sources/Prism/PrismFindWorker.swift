// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

/// One search per pane. A replacement may wait for a cancelled projection to
/// return, but typing more characters never queues more snapshots behind it.
@MainActor
final class PrismFindWorker {
    private struct Job: Sendable {
        let search: @Sendable () -> PrismFindResult
        let finish: @MainActor (PrismFindResult) -> Void
    }

    private var task: Task<Void, Never>?
    private var replacement: Job?
    private var waiting: [Bool] = []

    var pending: Bool { task?.isCancelled == false || replacement != nil }

    func enqueue(forward: Bool) -> Bool {
        guard TerminalFindAdmission.canQueue(waiting: waiting.count) else { return false }
        waiting.append(forward)
        return true
    }

    func next() -> Bool? { waiting.isEmpty ? nil : waiting.removeFirst() }

    func cancel() {
        task?.cancel()
        replacement = nil
        waiting.removeAll()
    }

    func run(
        search: @escaping @Sendable () -> PrismFindResult,
        finish: @escaping @MainActor (PrismFindResult) -> Void
    ) {
        let job = Job(search: search, finish: finish)
        if let task {
            task.cancel()
            replacement = job
        } else {
            start(job)
        }
    }

    private func start(_ job: Job) {
        task = Task.detached(priority: .userInitiated) { [weak self] in
            let result = Task.isCancelled ? nil : job.search()
            await self?.complete(job, result: result)
        }
    }

    private func complete(_ job: Job, result: PrismFindResult?) {
        task = nil
        if let replacement {
            self.replacement = nil
            start(replacement)
        } else if !Task.isCancelled, let result {
            job.finish(result)
        }
    }

    deinit { task?.cancel() }
}
