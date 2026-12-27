// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalDraftPanel {
    func interruptReview() {
        visit?.interruptRead()
        cancelReview()
    }

    var checkedPaste: EvidenceReceipt? {
        guard let source = sidebar.current?.sharing else { return nil }
        return sidebar.recipient?.evidence?.last(for: source)
    }

    func checkButton(_ receipt: EvidenceReceipt) -> NSButton {
        let button = DraftButton(title: "Check", target: self, action: #selector(openResult(_:)))
        button.controlSize = .small
        receipt.bind(button)
        return button
    }

    func focusCheck() -> Bool {
        guard !expanded, let button = checkedPaste?.button,
            button.isEnabled, button.window === window
        else { return false }
        return window?.makeFirstResponder(button) == true
    }

    @objc private func openResult(_ sender: NSButton) {
        guard !expanded, approval == nil, preflight == nil, let receipt = checkedPaste,
            sender === receipt.button, sender.isEnabled, sender.window === window,
            sidebar.pairing?.canAct == true,
            let visit = EvidenceVisit(panel: self, receipt: receipt)
        else { return }
        check(visit)
    }

    func endVisit() {
        let previous = visit
        visit = nil
        previous?.retire()
    }
}

extension EvidenceVisit {
    func yieldToPane(_ view: NSView) {
        guard let host = panel?.window?.windowController as? TerminalWindowController,
            host.paneViews.contains(view)
        else { return }
        panel?.collapse()
    }

    func display(_ text: String, as title: String) {
        guard isCurrent, let panel, let window = panel.window, let root = panel.documentView,
            let activity = panel.sidebar.pairing?.application?.copyActivity
        else { return }
        let content = TerminalReading.Content.checked(text, title: title, visit: self)
        let next = TerminalReading(content, log: activity.runtime, pasteboard: activity.pasteboard)
        let old = reader
        reader = next
        next.sidebar = panel.sidebar
        next.textView.returnFromCitation = { [weak self] in self?.restoreFocus() == true }
        next.view.frame = root.bounds
        root.addSubview(next.view)
        window.makeFirstResponder(next.textView)
        old?.view.removeFromSuperview()
        panel.resizeReview()
        next.view.layoutSubtreeIfNeeded()
        if let displayed, let row = displayed.row {
            _ = displayed.reveal(row.range, in: next.textView)
        }
        announceTerminalStatus(in: window, message: displayed?.title ?? title)
    }

    func layout(in reading: TerminalReading, scroll: NSScrollView) -> NSView {
        typealias Style = SharedSelectionStyle
        reading.textView.textContainerInset = NSSize(width: 9, height: 6)
        reading.textView.backgroundColor = Style.paper
        reading.textView.textColor = Style.ink
        scroll.backgroundColor = Style.paper
        configureFind(in: reading)
        let menu = menuButton()
        let next = EvidenceActionButton(
            title: "Next", target: self, action: #selector(self.next(_:)))
        next.controlSize = .small
        next.toolTip = "Check the next quoted line"
        next.isHidden = !hasNext
        let done = EvidenceActionButton(
            title: "Done", target: self, action: #selector(self.finish(_:)))
        done.controlSize = .small
        done.toolTip = "Return to the invoking pane (Escape)"
        let row = Style.row([menu, NSView(), next, done], height: 36)
        row.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        reading.textView.nextKeyView = menu
        menu.nextKeyView = hasNext ? next : done
        if hasNext { next.nextKeyView = done }
        done.nextKeyView = reading.textView
        return Style.surface(Style.panel, containing: Style.column([search, scroll, row]))
    }
}

extension EvidenceVisit {
    private func configureFind(in reading: TerminalReading) {
        reading.searchField.placeholderString = "Find in result"
        reading.searchField.cell?.setAccessibilityLabel("Find in result")
        reading.previousButton.title = "Find previous"
        reading.nextButton.title = "Find next"
        reading.useFindArrows()
        reading.status.drawsBackground = false
        reading.status.textColor = SharedSelectionStyle.ink
        reading.status.font = SharedSelectionStyle.statusFont(checking: true)
        search = SharedSelectionStyle.row(
            [reading.searchField, reading.status, reading.previousButton, reading.nextButton],
            height: 32)
        search.isHidden = true
    }

    func reveal(_ range: NSRange, in reading: TerminalReading, closingFind: Bool = false) {
        guard isCurrent, reader === reading, let displayed else { return }
        if closingFind {
            search.isHidden = true
            panel?.resizeReview()
        }
        let title = displayed.reveal(range, in: reading.textView)
        sourcePicker?.menu?.items.first?.title = title
        sourcePicker?.synchronizeTitleAndSelectedItem()
        sourcePicker?.setAccessibilityValue(title)
        sourcePicker?.toolTip = displayed.source?.label ?? title
        reading.textView.setAccessibilityLabel(
            String(title.prefix(1)) + title.dropFirst().lowercased())
    }
}
