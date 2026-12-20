// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The query and its current occurrence belong to the pane. Read a fresh
/// document on each command. Never retain the child's transcript here.
@MainActor
final class PrismFind {
    private let bar: TerminalFindControls
    private var hit: PrismFindDocument.Hit?

    init(view: PrismTerminalView) {
        bar = TerminalFindControls(log: view.copyActivity?.runtime)
        bar.isHidden = true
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

    private func present(in view: PrismTerminalView) {
        if bar.superview == nil {
            bar.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(bar)
            NSLayoutConstraint.activate([
                bar.topAnchor.constraint(equalTo: view.topAnchor),
                bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                bar.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor),
            ])
        }
        if bar.isHidden || view.window?.firstResponder === view {
            bar.searchText =
                view.selectedPlainText ?? view.findPasteboard.string(forType: .string) ?? ""
        }
        bar.isHidden = false
        bar.focusSearchField()
        if !bar.searchText.isEmpty { select(in: view, forward: true, after: nil) }
    }

    private func receive(_ command: TerminalFindCommand, in view: PrismTerminalView) {
        switch command {
        case .edit:
            saveQuery(view)
            select(in: view, forward: true, after: nil)
        case .options: select(in: view, forward: true, after: nil)
        case .navigate(let forward): navigate(in: view, forward: forward)
        case .dismiss:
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
                hit = nil
                bar.searchText = query
            }
        }
        guard !bar.searchText.isEmpty else { return present(in: view) }
        let current = hit?.selection == view.selectedRange() ? hit?.occurrence : nil
        select(in: view, forward: forward, after: current)
    }

    private func select(in view: PrismTerminalView, forward: Bool, after: NSRange?) {
        hit = nil
        guard let document = view.findDocument() else { return }
        do {
            hit = try document.find(
                bar.searchText, settings: bar.settings, forward: forward, after: after)
        } catch {
            clear(in: view, feedback: .message("Invalid regular expression"))
            return
        }
        guard let hit else {
            clear(in: view, feedback: bar.searchText.isEmpty ? .clear : .notFound)
            return
        }
        if hit.scroll != 0 { view.onScroll?(hit.scroll) }
        guard NSMaxRange(hit.selection) <= view.string.utf16.count else { return }
        view.setSelectedRange(hit.selection)
        bar.showFeedback(.clear)
    }

    private func clear(in view: PrismTerminalView, feedback: TerminalFindFeedback) {
        view.setSelectedRange(NSRange(location: 0, length: 0))
        bar.showFeedback(feedback)
    }
}
