// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
final class TerminalPanePicker: NSWindowController {
    private struct Origin {
        weak var window: NSWindow?
        weak var responder: NSResponder?
    }

    private let paneList = TerminalPanePickerList()
    private var search: NSSearchField { paneList.search }
    private var table: NSTableView { paneList.table }
    private lazy var questionPreview = TerminalPaneQuestionPreview(
        target: self, closeAction: #selector(closeQuestion))
    private let announce: @MainActor (NSWindow, String) -> Void
    private let reveal: @MainActor (UUID) -> Bool
    private var origin: Origin?
    private var choices: [TerminalPaneChoice] = []
    private var rows: [TerminalPaneChoice] = []
    var isOpen: Bool { origin != nil }

    init(
        announce: @escaping @MainActor (NSWindow, String) -> Void =
            postTerminalAccessibilityAnnouncement,
        reveal: @escaping @MainActor (UUID) -> Bool
    ) {
        self.announce = announce
        self.reveal = reveal
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 330),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        super.init(window: panel)
        panel.title = "Switch Pane"
        panel.contentMinSize = NSSize(width: 360, height: 220)
        panel.isExcludedFromWindowsMenu = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.delegate = self
        panel.contentView = makeContent()
    }

    required init?(coder: NSCoder) { nil }

    func present(_ choices: [TerminalPaneChoice], from source: NSWindow?) {
        guard let window, !isOpen else { return }
        origin = Origin(window: source, responder: source?.firstResponder)
        search.stringValue = ""
        self.choices = choices
        updateRows(selectingDefault: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
        search.selectText(nil)
    }

    func refresh(_ choices: [TerminalPaneChoice]) {
        guard isOpen, choices != self.choices else { return }
        self.choices = choices
        updateRows(selectingDefault: false)
    }

    func dismiss(restoringFocus: Bool = false) {
        guard let origin else { return }
        self.origin = nil
        window?.orderOut(nil)
        hideQuestionPreview(restoringSearchFocus: false)
        choices = []
        rows = []
        table.reloadData()
        guard restoringFocus, let source = origin.window, source.isVisible,
            source.canRevealTerminalTab
        else { return }
        source.makeKeyAndOrderFront(nil)
        if let responder = origin.responder { source.makeFirstResponder(responder) }
    }

    private var selected: TerminalPaneChoice? {
        rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil
    }

    private func updateRows(selectingDefault: Bool) {
        let id = selected?.id
        let selectionWasVisible = id != nil && isRowVisible(table.selectedRow)
        let viewport = selectingDefault ? nil : TerminalPanePickerViewport(table: table, rows: rows)
        rows = TerminalPaneChoice.filter(choices, query: search.stringValue)
        table.reloadData()
        viewport?.restore(in: table, rows: rows)
        let index =
            selectingDefault
            ? TerminalPaneChoice.selection(in: rows, keeping: id) : rows.firstIndex { $0.id == id }
        if let index {
            let selectionLeftView = selectionWasVisible && !isRowVisible(index)
            select(index, scrolling: selectingDefault || selectionLeftView)
        } else {
            table.deselectAll(nil)
        }
        updateQuestionButton()
        setFeedback(rows.isEmpty ? "No matching panes" : "")
    }

    private func isRowVisible(_ row: Int) -> Bool {
        TerminalPanePickerViewport.visibleDocumentRect(in: table).intersects(table.rect(ofRow: row))
    }

    private func moveSelection(by step: Int) {
        guard !rows.isEmpty else { return }
        select(min(max(0, table.selectedRow + step), rows.count - 1))
    }

    private func select(_ row: Int, scrolling: Bool = true) {
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        if scrolling { table.scrollRowToVisible(row) }
    }

    @objc private func openSelection() {
        guard let selected else { return }
        if reveal(selected.id) {
            dismiss()
            return
        }
        setFeedback("Pane unavailable. Choose another pane.")
    }

    @objc private func readQuestion() {
        guard isOpen, questionPreview.isHidden, let question = selected?.question else { return }
        window?.title = "Full Question"
        paneList.hideForQuestion()
        questionPreview.show(question)
    }

    @objc private func closeQuestion() {
        guard !questionPreview.isHidden else { return }
        hideQuestionPreview(restoringSearchFocus: true)
        // Opening the reader required a selected row. An empty list is new feedback.
        if rows.isEmpty { announceVisibleFeedback() }
    }

    private func hideQuestionPreview(restoringSearchFocus: Bool) {
        window?.title = "Switch Pane"
        paneList.show(restoringSearchFocus: restoringSearchFocus)
        questionPreview.hide()
    }

    private func updateQuestionButton() {
        paneList.questionButton.isEnabled = selected?.question != nil
    }

    private func setFeedback(_ message: String) {
        if paneList.setFeedback(message) { announceVisibleFeedback() }
    }

    private func announceVisibleFeedback() {
        guard let message = paneList.visibleFeedback, let window else { return }
        announce(window, message)
    }

    private func makeContent() -> NSView {
        search.delegate = self
        paneList.questionButton.target = self
        paneList.questionButton.action = #selector(readQuestion)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelection)
        return makePanePickerContent(list: paneList, reader: questionPreview)
    }
}

@MainActor
private func makePanePickerContent(list: NSView, reader: NSView) -> NSView {
    let content = NSView()
    for view in [list, reader] {
        view.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            view.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            view.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            view.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
        ])
    }
    return content
}

extension TerminalPanePicker: NSWindowDelegate, NSSearchFieldDelegate, NSTableViewDataSource,
    NSTableViewDelegate
{
    func windowDidResignKey(_ notification: Notification) { dismiss() }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        dismiss(restoringFocus: true)
        return false
    }

    func controlTextDidChange(_ notification: Notification) { updateRows(selectingDefault: true) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool
    {
        switch command {
        case #selector(NSResponder.moveUp(_:)): moveSelection(by: -1)
        case #selector(NSResponder.moveDown(_:)): moveSelection(by: 1)
        case #selector(NSResponder.insertNewline(_:)): openSelection()
        case #selector(NSResponder.cancelOperation(_:)): dismiss(restoringFocus: true)
        default: return false
        }
        return true
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableViewSelectionDidChange(_ notification: Notification) { updateQuestionButton() }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        rows[row].question == nil ? tableView.rowHeight : 64
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int)
        -> NSView?
    {
        TerminalPanePickerCell(rows[row])
    }
}
