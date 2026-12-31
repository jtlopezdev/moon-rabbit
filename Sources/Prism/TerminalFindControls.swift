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
        let cell = field.configureFind(delegate: self, keepsQuery: false)
        field.labelSearch("Find", as: "Find in Terminal")
        field.target = self
        field.action = #selector(searchFieldAction)
        field.searchMenuTemplate = makeMenu()
        let options = cell.searchButtonCell
        options?.image?.accessibilityDescription = "Find Options"
        options?.setAccessibilityLabel("Find Options")
    }

    private func installControls() {
        feedback.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        feedback.isHidden = true
        let stack = NSStackView.column(
            [field, feedback], spacing: feedbackInsets.above, filling: [field])
        pinSubview(stack, sides: 4, top: 2, bottom: feedbackInsets.below)
        let preferredWidth = widthAnchor.constraint(equalToConstant: 320)
        preferredWidth.priority = .defaultHigh
        preferredWidth.isActive = true
        feedback.widthAnchor.constraint(lessThanOrEqualTo: field.widthAnchor).isActive = true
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
        menu.addCommand("Find Previous", #selector(previous), target: self)
        menu.addCommand("Find Next", #selector(next), target: self)
        menu.addItem(.separator())
        let options = MenuChoices<WritableKeyPath<TerminalFindOptions, Bool>>(
            menu: menu, target: self, action: #selector(toggleOption(_:)))
        func option(_ title: String, _ key: WritableKeyPath<TerminalFindOptions, Bool>) {
            options.add(title, key, checked: settings[keyPath: key])
        }
        option("Match Case", \.caseSensitive)
        option("Regular Expression", \.regex)
        option("Whole Words", \.wholeWord)
        menu.addItem(.separator())
        menu.addCommand("Done", #selector(dismiss), target: self)
        return menu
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
