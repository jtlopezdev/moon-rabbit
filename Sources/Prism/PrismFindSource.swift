// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The same session owns both sides. Building a document uses only the
/// sampled value. Committing can refuse or abandon a retired session.
struct PrismFindSource: Sendable {
    let cells: Int
    let page: PrismMachine?
    let document: @Sendable () -> PrismFindDocument
    let commit: @MainActor (_ scroll: Int, _ retrying: Bool) -> TerminalFindAdmission?
}

struct PrismFindRequest: Sendable {
    let text: String
    let settings: TerminalFindOptions
    let forward: Bool
    let previous: PrismFindPosition?

    private enum Retry: Sendable {
        case rescan
        // Keep the previous session out of the common request value.
        indirect case verify(PrismMachine, PrismFindPosition)
    }

    private var retry: Retry?
    var retrying: Bool { retry != nil }

    init(text: String, settings: TerminalFindOptions, forward: Bool, previous: PrismFindPosition?) {
        self.text = text
        self.settings = settings
        self.forward = forward
        self.previous = previous
    }

    /// Only the first forward literal is independent of the new suffix.
    /// Evicting complete lines ahead of it cannot add an earlier match.
    func retry(after result: PrismFindResult, from source: PrismFindSource) -> Self {
        var next = self
        if forward, previous == nil, !settings.regex, !settings.wholeWord,
            !text.utf8.contains(UInt8(ascii: "\n")), let page = source.page,
            case .found(let match) = result,
            match.hit.scroll > 0
        {
            next.retry = .verify(page, match)
        } else {
            next.retry = .rescan
        }
        return next
    }

    func search(in source: PrismFindSource) -> PrismFindResult {
        if case .verify(let page, let position) = retry, let current = source.page,
            let match = position.relocated(from: page, to: current)
        {
            return .found(match)
        }
        return search(in: source.document())
    }

    func search(in document: PrismFindDocument) -> PrismFindResult {
        let after = previous?.occurrence(in: document, text: text, settings: settings)
        do {
            let hit = try document.find(text, settings: settings, forward: forward, after: after)
            guard let hit else { return .missing }
            return .found(PrismFindPosition(hit, in: document, text: text, settings: settings))
        } catch {
            return .invalid
        }
    }
}

enum PrismFindResult: Sendable {
    case found(PrismFindPosition)
    case missing, invalid

    var scroll: Int {
        if case .found(let position) = self { return position.hit.scroll }
        return 0
    }
}

/// Retain only the selected viewport. The same physical range can refer to
/// a different occurrence after a wrap, repaint, resize or alternate page.
struct PrismFindPosition: Sendable {
    private(set) var hit: PrismFindDocument.Hit
    private let text: String
    private let settings: TerminalFindOptions
    private let alternate: Bool
    private let rows: [PrismFindDocument.Row]

    init(
        _ hit: PrismFindDocument.Hit, in document: PrismFindDocument,
        text: String, settings: TerminalFindOptions
    ) {
        self.hit = hit
        self.text = text
        self.settings = settings
        alternate = document.alternate
        rows = Array(document.viewport(scroll: hit.scroll))
    }

    func resized(
        from old: PrismMachine, to new: PrismMachine,
        before: [PrismHistorySelection], after: [PrismHistorySelection]
    ) -> Self? {
        guard before.count == 1, after.count == 1, old.alternate == new.alternate else {
            return nil
        }
        let original = PrismFindDocument(viewportOf: old)
        guard matchesViewport(original),
            let source = original.ranges(of: before[0], in: old.document.viewport),
            source.physical == hit.selection
        else { return nil }
        let resized = PrismFindDocument(viewportOf: new)
        guard let target = resized.ranges(of: after[0], in: new.document.viewport),
            target.logical.length == source.logical.length
        else { return nil }
        // A regex can match one scalar inside the selected grapheme.
        var match = hit.occurrence
        match.location += target.logical.location - source.logical.location
        let moved = PrismFindDocument.Hit(scroll: 0, selection: target.physical, occurrence: match)
        return Self(moved, in: resized, text: text, settings: settings)
    }

    // A hit in older history starts at the top of its destination viewport.
    // Reuse its local offsets only if the entire viewport and the surviving
    // search prefix are still present, including their line boundaries.
    fileprivate func relocated(from old: PrismMachine, to next: PrismMachine) -> Self? {
        let top = old.historyCount - old.scrolledBack - hit.scroll
        guard let kept = next.retainedLinePrefix(of: old, endingBefore: top + old.rows),
            kept.lowerBound <= top
        else { return nil }
        let scroll = next.historyCount - next.scrolledBack - (top - kept.lowerBound)
        guard scroll > 0 else { return nil }
        var copy = self
        copy.hit = .init(scroll: scroll, selection: hit.selection, occurrence: hit.occurrence)
        return copy
    }

    func occurrence(in document: PrismFindDocument, text: String, settings: TerminalFindOptions)
        -> NSRange?
    {
        guard self.text.utf8.elementsEqual(text.utf8), self.settings == settings,
            matchesViewport(document)
        else { return nil }
        return hit.occurrence
    }

    private func matchesViewport(_ document: PrismFindDocument) -> Bool {
        guard alternate == document.alternate else { return false }
        return rows.elementsEqual(document.viewport()) { lhs, rhs in
            lhs.joined == rhs.joined && lhs.unused == rhs.unused && lhs.startsWide == rhs.startsWide
                && lhs.text.utf8.elementsEqual(rhs.text.utf8)
        }
    }
}

extension PrismSession {
    // Only value copies cross the intake lock. Both text projection and
    // matching run outside it, as do AppKit and the view's callbacks.
    func findSource() -> PrismFindSource? {
        guard !isClosed else { return nil }
        let (page, sampled) = sampleForFind()
        return PrismFindSource(
            cells: (page.historyCount + page.rows) * page.columns,
            page: page,
            document: {
                PrismFindDocument(
                    rows: page.textRows(), first: page.historyCount - page.scrolledBack,
                    height: page.rows, alternate: page.alternate)
            },
            commit: { [weak self] scroll, retrying in
                self?.commitFind(sampled, scroll: scroll, retrying: retrying)
            })
    }
}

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
