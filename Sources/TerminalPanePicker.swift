// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
final class TerminalPanePicker: NSWindowController {
    private struct Origin {
        weak var window: NSWindow?
        weak var responder: NSResponder?
    }

    private let search = NSSearchField()
    private let table = NSTableView()
    private let feedback = NSTextField(labelWithString: "")
    private let announce: @MainActor (NSWindow, String) -> Void
    private let reveal: @MainActor (UUID) -> Bool
    private var origin: Origin?
    private var choices: [TerminalPaneChoice] = []
    private var rows: [TerminalPaneChoice] = []
    var isOpen: Bool { origin != nil }

    init(
        announce: @escaping @MainActor (NSWindow, String) -> Void = announceTerminalStatus,
        reveal: @escaping @MainActor (UUID) -> Bool
    ) {
        self.announce = announce
        self.reveal = reveal
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 330),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        super.init(window: panel)
        panel.title = "Switch Pane"
        panel.contentMinSize = NSSize(width: 320, height: 220)
        panel.isExcludedFromWindowsMenu = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.delegate = self
        panel.contentView = makeContent()
    }

    required init?(coder: NSCoder) { nil }

    func present(_ choices: [TerminalPaneChoice], from source: NSWindow?) {
        guard let window, prepare(choices, from: source) else { return }
        window.center()
        window.makeKeyAndOrderFront(nil)
        search.selectText(nil)
    }

    func prepare(_ choices: [TerminalPaneChoice], from source: NSWindow?) -> Bool {
        guard !isOpen else { return false }
        origin = Origin(window: source, responder: source?.firstResponder)
        search.stringValue = ""
        self.choices = choices
        updateRows(selectingDefault: true)
        return true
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
        let previous = rows
        rows = TerminalPaneChoice.filter(choices, query: search.stringValue)
        // A title can remove a search match, even if the next title restores it.
        // Reuse cells only after reconciling membership and order for this change.
        if !selectingDefault && previous.elementsEqual(rows, by: TerminalPanePickerCell.canRetitle)
        {
            updateTitles(from: previous)
        } else {
            table.reloadData()
            let index =
                selectingDefault
                ? TerminalPaneChoice.selection(in: rows, keeping: id)
                : rows.firstIndex { $0.id == id }
            if let index { select(index) } else { table.deselectAll(nil) }
        }
        setFeedback(rows.isEmpty ? "No matching panes" : "")
    }

    private func updateTitles(from previous: [TerminalPaneChoice]) {
        for index in rows.indices where previous[index].title != rows[index].title {
            // Offscreen cells will read the new title from rows when created.
            let view = table.view(atColumn: 0, row: index, makeIfNecessary: false)
            (view as? TerminalPanePickerCell)?.updateTitle(rows[index].title)
        }
    }

    private func moveSelection(by step: Int) {
        guard !rows.isEmpty else { return }
        select(min(max(0, table.selectedRow + step), rows.count - 1))
    }

    private func select(_ row: Int) {
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    @objc private func openSelection() {
        guard let selected else { return }
        if reveal(selected.id) {
            dismiss()
            return
        }
        setFeedback("Pane unavailable. Choose another pane.")
    }

    private func setFeedback(_ message: String) {
        guard feedback.stringValue != message else { return }
        feedback.stringValue = message
        feedback.isHidden = message.isEmpty
        guard !message.isEmpty, let window else { return }
        announce(window, message)
    }
}

extension TerminalPanePicker {
    private func makeContent() -> NSView {
        search.placeholderString = "Search panes"
        search.cell?.setAccessibilityLabel("Search panes")
        search.delegate = self
        feedback.isHidden = true
        let scroll = makeTableScrollView()
        let stack = NSStackView(views: [search, scroll, feedback])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
            search.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        return content
    }

    private func makeTableScrollView() -> NSScrollView {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Pane"))
        table.addTableColumn(column)
        table.headerView = nil
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.rowHeight = 46
        table.backgroundColor = .textBackgroundColor
        table.refusesFirstResponder = true
        table.setAccessibilityLabel("Terminal panes")
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelection)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        return scroll
    }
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

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int)
        -> NSView?
    {
        TerminalPanePickerCell(rows[row])
    }
}
