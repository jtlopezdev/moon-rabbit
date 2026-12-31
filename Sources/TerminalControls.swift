// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension NSView {
    func pinSubview(
        _ view: NSView, sides: CGFloat = 0, top: CGFloat = 0, bottom: CGFloat = 0
    ) {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: leadingAnchor, constant: sides),
            view.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -sides),
            view.topAnchor.constraint(equalTo: topAnchor, constant: top),
            view.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -bottom),
        ])
    }
}

extension NSStackView {
    // Labels may keep their intrinsic width while fields and documents fill the column.
    static func column(
        _ views: [NSView], spacing: CGFloat = 0, filling: [NSView]? = nil,
        insets: NSEdgeInsets? = nil
    ) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        if let insets { stack.edgeInsets = insets }
        let margin = insets.map { $0.left + $0.right } ?? 0
        for child in filling ?? views {
            child.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -margin).isActive =
                true
        }
        return stack
    }
}

// AppKit finishes pending text checks when the editor resigns first responder.
// Keep literal queries and patterns off the window's shared editor.
private final class TerminalQueryCell: NSSearchFieldCell {
    // Retained readings keep their query independent of the system Find panel.
    var keepsQuery = false
    private lazy var editor: NSTextView = {
        let editor = NSTextView()
        editor.isFieldEditor = true
        editor.enabledTextCheckingTypes = 0
        if keepsQuery { editor.usesFindPanel = false }
        return editor
    }()

    override func fieldEditor(for controlView: NSView) -> NSTextView? { editor }
}

extension NSSearchField {
    @discardableResult
    func configureFind(delegate: any NSSearchFieldDelegate, keepsQuery: Bool) -> NSSearchFieldCell {
        let cell = TerminalQueryCell(textCell: "")
        cell.keepsQuery = keepsQuery
        self.cell = cell
        isBezeled = true
        isEditable = true
        self.delegate = delegate
        sendsWholeSearchString = true
        return cell
    }

    func labelSearch(_ placeholder: String, as label: String? = nil) {
        placeholderString = placeholder
        cell?.setAccessibilityLabel(label ?? placeholder)
    }
}

extension NSButton {
    func showSymbol(_ name: String, label: String) {
        setAccessibilityLabel(label)
        toolTip = label
        image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        imagePosition = .imageOnly
    }
}
