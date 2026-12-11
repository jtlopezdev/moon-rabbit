// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
final class TerminalPanePickerList: NSStackView {
    let search = NSSearchField()
    let questionButton = NSButton(title: "Read Question…", target: nil, action: nil)
    let table = NSTableView()
    private let feedback = NSTextField(labelWithString: "")
    private var searchSelection: NSRange?

    init() {
        super.init(frame: .zero)
        search.placeholderString = "Search panes"
        search.cell?.setAccessibilityLabel("Search panes")
        questionButton.keyEquivalent = "i"
        questionButton.keyEquivalentModifierMask = [.command]
        questionButton.toolTip = "Read the selected question (⌘I)"
        feedback.isHidden = true
        let controls = NSStackView(views: [search, questionButton])
        let scroll = makeTableScrollView()
        orientation = .vertical
        alignment = .leading
        spacing = 8
        for view in [controls, scroll, feedback] { addArrangedSubview(view) }
        controls.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        scroll.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    func hideForQuestion() {
        searchSelection = search.currentEditor()?.selectedRange
        isHidden = true
    }

    func show(restoringSearchFocus: Bool) {
        let selection = searchSelection
        searchSelection = nil
        isHidden = false
        guard restoringSearchFocus else { return }
        search.selectText(nil)
        if let selection { search.currentEditor()?.selectedRange = selection }
    }

    var visibleFeedback: String? {
        feedback.isHiddenOrHasHiddenAncestor ? nil : feedback.stringValue
    }

    func setFeedback(_ message: String) -> Bool {
        guard feedback.stringValue != message else { return false }
        feedback.stringValue = message
        feedback.isHidden = message.isEmpty
        return true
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
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        return scroll
    }
}
