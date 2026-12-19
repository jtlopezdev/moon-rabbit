// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm

@MainActor
final class TerminalFindControls: NSVisualEffectView, TerminalFindBar, NSSearchFieldDelegate {
    private let log: TerminalRuntimeLog?
    private let field = NSSearchField()
    private let feedback = TerminalTextLabel.wrapping("")
    private let windowIsKey: @MainActor (NSWindow) -> Bool
    private let announce: @MainActor (NSWindow, String) -> Void
    weak var findBarDelegate: TerminalFindBarDelegate?
    private(set) var options = SearchOptions()

    var searchText: String {
        get { field.stringValue }
        set { field.stringValue = newValue }
    }

    // Startup assigns activity after constructing the session. Read it when the bar opens.
    static func provider(for terminal: SystemAppearanceTerminalView) -> () -> any TerminalFindBar {
        { [weak terminal] in TerminalFindControls(log: terminal?.copyActivity?.runtime) }
    }

    init(
        log: TerminalRuntimeLog? = nil,
        windowIsKey: @escaping @MainActor (NSWindow) -> Bool = { $0.isKeyWindow },
        announce: @escaping @MainActor (NSWindow, String) -> Void = announceTerminalStatus
    ) {
        self.log = log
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
        let cell = FindSearchCell(textCell: "")
        field.cell = cell
        field.isBezeled = true
        field.isEditable = true
        field.placeholderString = "Find"
        cell.setAccessibilityLabel("Find in Terminal")
        field.delegate = self
        field.target = self
        field.action = #selector(searchFieldAction)
        field.sendsWholeSearchString = true
        field.searchMenuTemplate = makeMenu()
        let options = cell.searchButtonCell
        options?.image?.accessibilityDescription = "Find Options"
        options?.setAccessibilityLabel("Find Options")
    }

    private func installControls() {
        feedback.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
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
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            field.widthAnchor.constraint(equalTo: stack.widthAnchor),
            feedback.widthAnchor.constraint(equalTo: field.widthAnchor),
        ])
    }

    func setFindStatus(_ status: TerminalFindStatus) {
        let message =
            switch status {
            case .notFound: "No matches"
            case .message(let message): options.regex ? "\(message). Turn it off." : message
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
            navigate(forward: !backward)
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

    private func navigate(forward: Bool) {
        guard let findBarDelegate else { return }
        guard let log else { return findBarDelegate.findBar(self, findNext: forward) }
        log.measure(forward ? .findNext : .findPrevious) {
            (findBarDelegate.findBar(self, findNext: forward), .dispatched)
        }
    }

    @objc private func previous() { navigate(forward: false) }
    @objc private func next() { navigate(forward: true) }
    @objc private func dismiss() { findBarDelegate?.findBarClose(self) }
}

// Find accepts literal terminal text and regular expressions. AppKit finishes
// pending text checks synchronously when the editor resigns first responder.
// Keep this policy off the window's shared editor.
private final class FindSearchCell: NSSearchFieldCell {
    private lazy var editor: NSTextView = {
        let editor = NSTextView()
        editor.isFieldEditor = true
        editor.enabledTextCheckingTypes = 0
        return editor
    }()

    override func fieldEditor(for controlView: NSView) -> NSTextView? { editor }
}
