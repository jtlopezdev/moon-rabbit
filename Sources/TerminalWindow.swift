// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
final class TerminalWindow: NSWindow {
    static let defaultContentRect = NSRect(x: 0, y: 0, width: 720, height: 450)
    private(set) var theme: TerminalTheme = .moonRabbit
    private(set) var customTabTitle: String?
    private var automaticTitle = TerminalTabTitle.standard(label: "", toolTip: "")
    private let chrome = NSView()
    private let titlebar = TerminalTitlebar()
    private let split = TerminalSplitView()
    var onResponderFocused: ((NSView) -> Void)?
    var onReveal: (() -> Void)?
    weak var scrollbackExports: TerminalScrollbackExports?

    override func makeKeyAndOrderFront(_ sender: Any?) {
        let wasVisible = isVisible
        super.makeKeyAndOrderFront(sender)
        if !wasVisible && isVisible && !isKeyWindow { onReveal?() }
    }

    func canRefreshDirectoryTitle(isUnoccluded: @MainActor (NSWindow) -> Bool) -> Bool {
        // The selected window displays the directory titles of the whole tab group.
        let titleWindow =
            tabGroup?.isTabBarVisible == true ? tabGroup?.selectedWindow ?? self : self
        return titleWindow.isVisible && !titleWindow.isMiniaturized && isUnoccluded(titleWindow)
    }

    func setTerminalTitle(_ presentation: TerminalTabTitle) {
        automaticTitle = presentation
        let toolTip = presentation.toolTip
        if tab.toolTip != toolTip { tab.toolTip = toolTip }
        updateWindowTitle()
    }

    func setCustomTabTitle(_ proposed: String?) {
        let label = proposed.flatMap(TerminalTabTitle.explicit)
        guard label != customTabTitle else { return }
        customTabTitle = label
        updateWindowTitle()
    }

    private func updateWindowTitle() {
        let label = customTabTitle ?? automaticTitle.label
        if title != label { title = label }
        updateTitlebar()
    }

    private func updateTitlebar() {
        let status = automaticTitle.titlebarSubtitle(
            hasCustomTitle: customTabTitle != nil, attention: subtitle)
        titlebar.update(title: title, subtitle: status)
    }

    @discardableResult
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let accepted = super.makeFirstResponder(responder)
        if accepted, let view = firstResponder as? NSView {
            onResponderFocused?(view)
        }
        return accepted
    }

    func install(_ terminal: NSView) {
        let standardFrame = frame
        styleMask.insert(.fullSizeContentView)
        setFrame(standardFrame, display: false)
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        contentView = chrome
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = .top
        accessory.view = titlebar
        addTitlebarAccessoryViewController(accessory)
        installSplitView()
        split.addArrangedSubview(TerminalPaneChrome(terminal: terminal))
    }

    func addSplitPane(_ terminal: NSView, direction: SplitDirection) {
        split.isVertical = direction.usesVerticalDivider
        split.addArrangedSubview(TerminalPaneChrome(terminal: terminal))
        chrome.layoutSubtreeIfNeeded()
        split.adjustSubviews()
        let position = direction.centeredDivider(
            in: split.bounds.size, thickness: split.dividerThickness)
        split.setPosition(position, ofDividerAt: 0)
    }

    func removeSplitPane(_ terminal: NSView) {
        guard let pane = terminal.superview, pane.superview === split else { return }
        split.removeArrangedSubview(pane)
        split.adjustSubviews()
    }

    private func installSplitView() {
        split.isVertical = true
        split.dividerStyle = .paneSplitter
        split.translatesAutoresizingMaskIntoConstraints = false
        chrome.addSubview(split)
        let area = chrome.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            split.topAnchor.constraint(equalTo: area.topAnchor),
            split.bottomAnchor.constraint(equalTo: area.bottomAnchor),
            split.leftAnchor.constraint(equalTo: area.leftAnchor),
            split.rightAnchor.constraint(equalTo: area.rightAnchor),
        ])
    }

    func applyTheme(_ theme: TerminalTheme) {
        guard self.theme != theme else { return }
        self.theme = theme
        split.needsDisplay = true
        (tab.accessoryView as? TerminalTabBadge)?.applyTheme(theme)
    }

    func setFocusedPane(_ view: NSView) {
        split.setFocusedPane(view)
    }

    func setTabIndicator(_ indicator: TerminalTabIndicator?) {
        guard (tab.accessoryView as? TerminalTabBadge)?.indicator != indicator else { return }
        tab.accessoryView = indicator.map { TerminalTabBadge($0, theme: theme) }
        subtitle = indicator?.label ?? ""
        updateTitlebar()
    }
}

extension NSWindow {
    func revealTerminalTab() {
        tabGroup?.selectedWindow = self
        makeKeyAndOrderFront(nil)
    }
}
