// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The query and its current occurrence belong to the pane. Read a fresh
/// document on each command. Never retain the child's transcript here.
@MainActor
final class PrismFind {
    private let bar: TerminalFindControls
    private var position: PrismFindPosition?
    private let worker = PrismFindWorker()
    var pending: Bool { worker.pending }

    func cancel() {
        guard pending else { return }
        worker.cancel()
        bar.showFeedback(.clear)
    }

    init(view: PrismTerminalView) {
        bar = TerminalFindControls(log: view.copyActivity?.runtime)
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
        guard !request.text.isEmpty else { return clear(in: view, feedback: .clear) }
        search(request, in: view)
    }
}

extension PrismFind {
    private func search(_ request: PrismFindRequest, in view: PrismTerminalView) {
        guard let source = view.findSource() else { return worker.cancel() }
        let background = TerminalFindAdmission.useWorker(
            cells: source.cells, length: request.text.utf16.count, regex: request.settings.regex)
        let work = { @Sendable in request.search(in: source) }
        let owner = PrismFindOwner(view)
        let finish = { @MainActor [weak self, weak view] (result: PrismFindResult) in
            guard let self, let view, owner.permits(view), self.current(request) else {
                self?.worker.cancel()
                return
            }
            let decision = source.commit(result.scroll, request.retrying)
            if decision == .retry {
                return self.search(request.retry(after: result, from: source), in: view)
            }
            self.finish(result, decision: decision, in: view)
        }
        if background {
            view.setSelectedRange(NSRange(location: 0, length: 0))
            bar.showFeedback(.clear)
            worker.run(search: work, finish: finish)
        } else {
            finish(work())
        }
    }

    private func current(_ request: PrismFindRequest) -> Bool {
        bar.searchText.utf8.elementsEqual(request.text.utf8) && bar.settings == request.settings
    }

    private func finish(
        _ result: PrismFindResult, decision: TerminalFindAdmission?, in view: PrismTerminalView
    ) {
        guard let decision else { return worker.cancel() }
        if decision == .busy {
            install(in: view)
            clear(in: view, feedback: .changed)
        } else {
            show(result, in: view)
        }
        if let forward = worker.next() { advance(in: view, forward: forward) }
    }

    private func show(_ result: PrismFindResult, in view: PrismTerminalView) {
        switch result {
        case .found(let match):
            let range = match.hit.selection
            guard NSMaxRange(range) <= view.string.utf16.count else {
                return clear(in: view, feedback: .changed)
            }
            position = match
            view.setSelectedRange(range)
            bar.showFeedback(.clear)
        case .missing:
            clear(in: view, feedback: .notFound)
        case .invalid:
            clear(in: view, feedback: .message("Invalid regular expression"))
        }
    }

    private func clear(in view: PrismTerminalView, feedback: TerminalFindFeedback) {
        view.setSelectedRange(NSRange(location: 0, length: 0))
        bar.showFeedback(feedback)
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
