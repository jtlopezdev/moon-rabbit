// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Each pane keeps its own query and occurrence. Read a fresh document on each command.
@MainActor
final class PrismFind {
    // A worker is already idle when its completion runs. Even a synchronous
    // search for the same text can supersede it from inside an AppKit callback.
    private final class Attempt {}
    private var latest: Attempt?
    private let bar: TerminalFindControls
    private var position: PrismFindPosition?
    private let worker = PrismFindWorker()
    var pending: Bool { worker.pending }

    func cancel() {
        latest = nil
        let wasPending = pending
        worker.cancel()
        if wasPending { bar.showFeedback(.clear) }
    }

    func resized(
        from old: PrismMachine, to new: PrismMachine,
        before: [PrismHistorySelection], after: [PrismHistorySelection]
    ) {
        position = position?.resized(from: old, to: new, before: before, after: after)
    }

    init(view: PrismTerminalView) {
        bar = view.makeFindControls(view.copyActivity?.runtime)
        bar.isHidden = true
        bar.onEndEditing = { [weak self] in self?.cancel() }
        bar.onCommand = { [weak self, weak view] command in
            guard let view, view.canCopy() else { return }
            self?.receive(command, in: view)
        }
    }

    func perform(_ item: NSMenuItem, in view: PrismTerminalView) {
        switch item.tag {
        case Int(NSFindPanelAction.next.rawValue): navigate(in: view, forward: true)
        case Int(NSFindPanelAction.previous.rawValue): navigate(in: view, forward: false)
        case Int(NSFindPanelAction.setFindString.rawValue):
            guard let text = view.selectedPlainText, !text.isEmpty else { return }
            bar.searchText = text
            saveQuery(view)
            present(in: view)
        default: present(in: view)
        }
    }

    private func install(in view: PrismTerminalView) {
        if bar.superview == nil {
            bar.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(bar)
            NSLayoutConstraint.activate([
                bar.topAnchor.constraint(equalTo: view.topAnchor),
                bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                bar.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor),
            ])
        }
        bar.isHidden = false
    }

    private func present(in view: PrismTerminalView) {
        cancel()
        if bar.isHidden || view.window?.firstResponder === view {
            bar.searchText =
                view.selectedPlainText ?? view.findPasteboard.string(forType: .string) ?? ""
        }
        install(in: view)
        bar.focusSearchField()
        if !bar.searchText.isEmpty { select(in: view, forward: true, after: nil) }
    }

    private func receive(_ command: TerminalFindCommand, in view: PrismTerminalView) {
        switch command {
        case .edit, .options:
            cancel()
            bar.showFeedback(.clear)
            if case .edit = command { saveQuery(view) }
            select(in: view, forward: true, after: nil)
        case .navigate(let forward): navigate(in: view, forward: forward)
        case .dismiss:
            cancel()
            bar.isHidden = true
            view.window?.makeFirstResponder(view)
        }
    }

    private func saveQuery(_ view: PrismTerminalView) {
        let board = view.findPasteboard
        board.clearContents()
        board.setString(bar.searchText, forType: .string)
    }

    private func navigate(in view: PrismTerminalView, forward: Bool) {
        if bar.superview == nil || bar.isHidden {
            let query = view.findPasteboard.string(forType: .string) ?? ""
            if !query.utf8.elementsEqual(bar.searchText.utf8) {
                cancel()
                position = nil
                bar.searchText = query
            }
        }
        guard !bar.searchText.isEmpty else { return present(in: view) }
        if pending {
            if !worker.enqueue(forward: forward) {
                install(in: view)
                bar.showFeedback(.queueFull)
            }
            return
        }
        // A command during completion replaces the old request and its directions.
        cancel()
        advance(in: view, forward: forward)
    }

    private func advance(in view: PrismTerminalView, forward: Bool) {
        let current = position?.hit.selection == view.selectedRange() ? position : nil
        select(in: view, forward: forward, after: current)
    }

    private func select(in view: PrismTerminalView, forward: Bool, after: PrismFindPosition?) {
        let request = PrismFindRequest(
            text: bar.searchText, settings: bar.settings, forward: forward, previous: after)
        position = nil
        guard !request.text.isEmpty else {
            bar.showFeedback(.clear)
            view.setPresentedSelection(NSRange(location: 0, length: 0))
            return
        }
        search(request, in: view)
    }
}

extension PrismFind {
    private func search(_ request: PrismFindRequest, in view: PrismTerminalView) {
        let token = Attempt()
        latest = token
        let owner = PrismFindOwner(view)
        let owns = { @MainActor [weak self, weak view] in
            guard let self, let view, self.latest === token else { return false }
            let permitted = owner.permits(view) && self.current(request)
            guard self.latest === token else { return false }
            if !permitted { self.cancel() }
            return permitted
        }
        let source = view.findSource()
        guard owns() else { return }
        guard let source else { return cancel() }
        run(request, in: view, source: source, owns: owns)
    }

    private func run(
        _ request: PrismFindRequest, in view: PrismTerminalView, source: PrismFindSource,
        owns: @escaping @MainActor () -> Bool
    ) {
        let background = TerminalFindAdmission.useWorker(
            cells: source.cells, length: request.text.utf16.count, regex: request.settings.regex)
        let work = { @Sendable in request.search(in: source) }
        let finish = { @MainActor [weak self, weak view] (result: PrismFindResult) in
            guard let self, let view, owns() else { return }
            let decision = source.commit(result.scroll, request.retrying)
            guard owns() else { return }
            if decision == .retry {
                return self.search(request.retry(after: result, from: source), in: view)
            }
            self.finish(result, decision: decision, in: view, owns: owns)
        }
        if background {
            // Repeating Find on an unchanged miss must not announce it again
            // when the worker completes. Edits already cleared the old message.
            view.setPresentedSelection(NSRange(location: 0, length: 0))
            guard owns() else { return }
            worker.run(search: work, finish: finish)
        } else {
            finish(work())
        }
    }

    private func current(_ request: PrismFindRequest) -> Bool {
        bar.searchText.utf8.elementsEqual(request.text.utf8) && bar.settings == request.settings
    }

    private func finish(
        _ result: PrismFindResult, decision: TerminalFindAdmission?, in view: PrismTerminalView,
        owns: () -> Bool
    ) {
        guard let decision else { return cancel() }
        if decision == .busy {
            install(in: view)
            if owns() { clear(in: view, feedback: .changed, owns: owns) }
        } else {
            show(result, in: view, owns: owns)
        }
        if owns(), let forward = worker.next() { advance(in: view, forward: forward) }
    }

    private func show(_ result: PrismFindResult, in view: PrismTerminalView, owns: () -> Bool) {
        switch result {
        case .found(let match): show(match, in: view, owns: owns)
        case .missing: clear(in: view, feedback: .notFound, owns: owns)
        case .invalid:
            clear(in: view, feedback: .message("Invalid regular expression"), owns: owns)
        }
    }

    private func show(_ match: PrismFindPosition, in view: PrismTerminalView, owns: () -> Bool) {
        let range = match.hit.selection
        let length = view.string.utf16.count
        guard owns() else { return }
        guard NSMaxRange(range) <= length else {
            return clear(in: view, feedback: .changed, owns: owns)
        }
        position = match
        view.setPresentedSelection(range)
        if owns() { bar.showFeedback(.clear) }
    }

    private func clear(
        in view: PrismTerminalView, feedback: TerminalFindFeedback, owns: () -> Bool
    ) {
        view.setPresentedSelection(NSRange(location: 0, length: 0))
        if owns() { bar.showFeedback(feedback) }
    }
}

/// Losing or replacing the target cannot turn a completed search into an
/// action on another pane. A pending job keeps no AppKit object alive.
@MainActor
private struct PrismFindOwner {
    private weak var window: NSWindow?
    private weak var responder: NSResponder?
    private weak var session: PrismSession?

    init(_ view: PrismTerminalView) {
        window = view.window
        responder = window?.firstResponder
        session = view.fileSession
    }

    func permits(_ view: PrismTerminalView) -> Bool {
        view.window === window && window?.firstResponder === responder
            && view.fileSession === session && session?.isActivePane?() != false && view.canCopy()
    }
}
