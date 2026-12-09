// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm

extension TerminalApplicationDelegate {
    func makeFindMenu() -> NSMenu {
        let menu = NSMenu(title: "Find")
        addFindItem("Find…", action: .showFindPanel, key: "f", to: menu)
        addFindItem("Find Next", action: .next, key: "g", to: menu)
        addFindItem("Find Previous", action: .previous, key: "G", to: menu)
        let selection = menu.addItem(
            withTitle: "Use Selection for Find",
            action: #selector(SystemAppearanceTerminalView.useSelectionForFind(_:)),
            keyEquivalent: "e")
        selection.tag = Int(NSFindPanelAction.setFindString.rawValue)
        return menu
    }

    private func addFindItem(
        _ title: String, action: NSFindPanelAction, key: String, to menu: NSMenu
    ) {
        let item = menu.addItem(
            withTitle: title, action: #selector(findInTerminal(_:)), keyEquivalent: key)
        item.target = self
        item.tag = Int(action.rawValue)
    }
}

@MainActor
final class TerminalFindControls: NSVisualEffectView, TerminalFindBar, NSSearchFieldDelegate {
    private let field = NSSearchField()
    private let feedback = TerminalFindFeedback(labelWithString: "")
    private let windowIsKey: @MainActor (NSWindow) -> Bool
    private let announce: @MainActor (NSWindow, String) -> Void
    weak var findBarDelegate: TerminalFindBarDelegate?
    private(set) var options = SearchOptions()

    var searchText: String {
        get { field.stringValue }
        set { field.stringValue = newValue }
    }

    init(
        windowIsKey: @escaping @MainActor (NSWindow) -> Bool = { $0.isKeyWindow },
        announce: @escaping @MainActor (NSWindow, String) -> Void = { window, message in
            NSAccessibility.post(
                element: window, notification: .announcementRequested,
                userInfo: [
                    .announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
                ])
        }
    ) {
        self.windowIsKey = windowIsKey
        self.announce = announce
        super.init(frame: .zero)
        material = .popover
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 8
        configureSearchField()
        installControls()
    }

    required init?(coder: NSCoder) { nil }

    private func configureSearchField() {
        field.controlSize = .small
        field.placeholderString = "Find"
        field.cell?.setAccessibilityLabel("Find in Terminal")
        field.delegate = self
        field.target = self
        field.action = #selector(searchFieldAction)
        field.sendsWholeSearchString = true
        field.searchMenuTemplate = makeMenu()
        let options = (field.cell as? NSSearchFieldCell)?.searchButtonCell
        options?.image?.accessibilityDescription = "Find Options"
        options?.setAccessibilityLabel("Find Options")
    }

    private func installControls() {
        feedback.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        feedback.textColor = .textColor
        feedback.backgroundColor = .textBackgroundColor
        feedback.drawsBackground = true
        feedback.maximumNumberOfLines = 0
        feedback.lineBreakMode = .byWordWrapping
        feedback.isHidden = true
        let stack = NSStackView(views: [field, feedback])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let preferredWidth = widthAnchor.constraint(equalToConstant: 320)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            preferredWidth,
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            field.widthAnchor.constraint(equalTo: stack.widthAnchor),
            feedback.widthAnchor.constraint(equalTo: field.widthAnchor),
        ])
    }

    func setFindStatus(_ status: TerminalFindStatus) {
        let message =
            switch status {
            case .notFound: "No matches"
            case .message(let message): message
            case .none, .found, .matches: ""
            }
        guard feedback.stringValue != message else { return }
        feedback.stringValue = message
        feedback.isHidden = message.isEmpty
        if !message.isEmpty, let window, !isHiddenOrHasHiddenAncestor, windowIsKey(window) {
            announce(window, message)
        }
    }

    func focusSearchField() {
        field.selectText(nil)
    }

    func controlTextDidChange(_ notification: Notification) {
        findBarDelegate?.findBarSearchTextChanged(self)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool
    {
        switch command {
        case #selector(NSResponder.cancelOperation(_:)):
            dismiss()
        case #selector(NSResponder.insertNewline(_:)):
            let backward = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
            findBarDelegate?.findBar(self, findNext: !backward)
        default:
            return false
        }
        return true
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu(title: "Find")
        menu.addItem(withTitle: "Find Previous", action: #selector(previous), keyEquivalent: "")
            .target = self
        menu.addItem(withTitle: "Find Next", action: #selector(next), keyEquivalent: "")
            .target = self
        menu.addItem(.separator())
        menu.addItem(optionItem("Match Case", for: \.caseSensitive))
        menu.addItem(optionItem("Regular Expression", for: \.regex))
        menu.addItem(optionItem("Whole Words", for: \.wholeWord))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Done", action: #selector(dismiss), keyEquivalent: "").target = self
        return menu
    }

    private func optionItem(_ title: String, for option: WritableKeyPath<SearchOptions, Bool>)
        -> NSMenuItem
    {
        let item = NSMenuItem(title: title, action: #selector(toggleOption(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = option
        item.state = options[keyPath: option] ? .on : .off
        return item
    }

    @objc private func toggleOption(_ item: NSMenuItem) {
        guard let option = item.representedObject as? WritableKeyPath<SearchOptions, Bool> else {
            return
        }
        options[keyPath: option].toggle()
        field.searchMenuTemplate = makeMenu()
        findBarDelegate?.findBarOptionsChanged(self)
    }

    @objc private func searchFieldAction() {
        if searchText.isEmpty {
            findBarDelegate?.findBarSearchTextChanged(self)
        } else {
            next()
        }
    }

    @objc private func previous() { findBarDelegate?.findBar(self, findNext: false) }
    @objc private func next() { findBarDelegate?.findBar(self, findNext: true) }
    @objc private func dismiss() { findBarDelegate?.findBarClose(self) }
}

private final class TerminalFindFeedback: NSTextField {
    override var allowsVibrancy: Bool { false }
}
