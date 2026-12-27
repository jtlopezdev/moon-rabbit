// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

struct TerminalFindOptions: Equatable {
    var caseSensitive = false
    var regex = false
    var wholeWord = false
}

enum TerminalFindCommand {
    case edit, options
    case navigate(forward: Bool)
    case dismiss
}

enum TerminalFindFeedback {
    case clear, notFound, changed, queueFull
    case message(String)

    func label(regex: Bool) -> String {
        switch self {
        case .notFound: "No matches"
        case .changed: "Output changed. Find again."
        case .queueFull: "Find is busy. Try again."
        case .message(let message): regex ? "\(message). Turn it off." : message
        case .clear: ""
        }
    }
}

@MainActor
class TerminalFindControls: NSView, NSSearchFieldDelegate {
    private let log: TerminalRuntimeLog?
    private let field = NSSearchField()
    private let feedback = TerminalTextLabel.wrapping("")
    private let windowIsKey: @MainActor (NSWindow) -> Bool
    private let announce: @MainActor (NSWindow, String) -> Void
    var onEndEditing: (() -> Void)?
    var onCommand: ((TerminalFindCommand) -> Void)?
    private(set) var settings = TerminalFindOptions()

    // Clear the search field's focus ring and the rounded bottom corners.
    var feedbackInsets: (above: CGFloat, below: CGFloat) { (6, 4) }

    var searchText: String {
        get { field.stringValue }
        set { field.stringValue = newValue }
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
        configureSearchField()
        installControls()
    }

    required init?(coder: NSCoder) { nil }

    // AppKit's accessibility frame extends beyond the static text cell.
    // Give the glyphs and the surrounding pixels the same opaque backing.
    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }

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
        stack.spacing = feedbackInsets.above
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let preferredWidth = widthAnchor.constraint(equalToConstant: 320)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            preferredWidth,
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -feedbackInsets.below),
            field.widthAnchor.constraint(equalTo: stack.widthAnchor),
            feedback.widthAnchor.constraint(lessThanOrEqualTo: field.widthAnchor),
        ])
    }

    func showFeedback(_ status: TerminalFindFeedback) {
        let message = status.label(regex: settings.regex)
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

    func controlTextDidEndEditing(_ notification: Notification) {
        onEndEditing?()
    }

    func controlTextDidChange(_ notification: Notification) {
        dispatch(.edit)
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

    private func optionItem(_ title: String, for option: WritableKeyPath<TerminalFindOptions, Bool>)
        -> NSMenuItem
    {
        let item = NSMenuItem(title: title, action: #selector(toggleOption(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = option
        item.state = settings[keyPath: option] ? .on : .off
        return item
    }

    @objc private func toggleOption(_ item: NSMenuItem) {
        guard let option = item.representedObject as? WritableKeyPath<TerminalFindOptions, Bool>
        else {
            return
        }
        settings[keyPath: option].toggle()
        field.searchMenuTemplate = makeMenu()
        dispatch(.options)
    }

    @objc private func searchFieldAction() {
        if searchText.isEmpty {
            dispatch(.edit)
        } else {
            next()
        }
    }

    func dispatch(_ command: TerminalFindCommand) { onCommand?(command) }

    private func navigate(forward: Bool) {
        guard let log else { return dispatch(.navigate(forward: forward)) }
        log.measure(forward ? .findNext : .findPrevious) {
            (dispatch(.navigate(forward: forward)), .dispatched)
        }
    }

    @objc private func previous() { navigate(forward: false) }
    @objc private func next() { navigate(forward: true) }
    @objc private func dismiss() { dispatch(.dismiss) }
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
