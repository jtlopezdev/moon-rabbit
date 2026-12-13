// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
final class TerminalWindow: NSWindow {
    static let defaultContentRect = NSRect(x: 0, y: 0, width: 720, height: 450)
    static let minimumFrameSize = NSSize(width: 260, height: 150)
    private(set) var theme: TerminalTheme = .moonRabbit
    private(set) var customTabTitle: String?
    private var automaticTitle = TerminalTabTitle.standard(label: "", toolTip: "")
    private let chrome = NSView()
    private let titlebarBackground = TerminalTitlebarBackground()
    private let titlebar = TerminalTitlebar()
    private let split = TerminalSplitView()
    var splitDirection: SplitDirection? {
        guard split.arrangedSubviews.count == 2 else { return nil }
        return split.isVertical ? .right : .below
    }
    var splitDividerFraction: Double? {
        guard let direction = splitDirection, let primary = split.arrangedSubviews.first
        else { return nil }
        return splitGeometry(direction).fraction(of: direction.extent(in: primary.frame.size))
    }
    var onFirstResponderChanged: ((NSResponder?) -> Void)?
    var onReveal: (() -> Void)?
    var onTabSelected: (() -> Void)?
    private weak var observedTabGroup: NSWindowTabGroup?
    private var tabSelectionObservation: NSKeyValueObservation?

    override func makeKeyAndOrderFront(_ sender: Any?) {
        let wasVisible = isVisible
        super.makeKeyAndOrderFront(sender)
        if !wasVisible && isVisible && !isKeyWindow { onReveal?() }
    }

    func watchTabSelection() {
        let group = tabGroup
        guard onTabSelected != nil, group !== observedTabGroup else { return }
        observedTabGroup = group
        tabSelectionObservation = group?.observe(\.selectedWindow) { [weak self] group, _ in
            let groupID = ObjectIdentifier(group)
            // AppKit changes a native tab group on the main thread.
            MainActor.assumeIsolated {
                guard let self, let current = self.tabGroup, ObjectIdentifier(current) == groupID,
                    current.selectedWindow === self
                else { return }
                self.onTabSelected?()
            }
        }
    }

    func stopWatchingTabSelection() {
        onTabSelected = nil
        tabSelectionObservation = nil
        observedTabGroup = nil
    }

    func canRefreshDirectoryTitle(isUnoccluded: @MainActor (NSWindow) -> Bool) -> Bool {
        // The selected window displays the directory titles of the whole tab group.
        let titleWindow =
            tabGroup?.isTabBarVisible == true ? tabGroup?.selectedWindow ?? self : self
        return titleWindow.isVisible && !titleWindow.isMiniaturized && isUnoccluded(titleWindow)
    }

    func setTerminalTitle(_ presentation: TerminalTabTitle) {
        guard automaticTitle != presentation else { return }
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
        tab.updateTerminalTitle(label)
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
        if accepted { onFirstResponderChanged?(firstResponder) }
        return accepted
    }

    func install(_ terminal: NSView) {
        let standardFrame = frame
        styleMask.insert(.fullSizeContentView)
        setFrame(standardFrame, display: false)
        // The top accessory draws the title. AppKit otherwise exposes a second, undrawn label.
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        contentView = chrome
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = .top
        accessory.view = titlebar
        addTitlebarAccessoryViewController(accessory)
        installContentViews()
        split.addArrangedSubview(TerminalPaneChrome(terminal: terminal))
    }

    func attachSplitPane(_ terminal: NSView, direction: SplitDirection) {
        split.isVertical = direction.usesVerticalDivider
        split.addArrangedSubview(TerminalPaneChrome(terminal: terminal))
    }

    func layoutTerminalPanes(dividerFraction: Double?, minimumViewportSizes: [CGSize]) {
        chrome.layoutSubtreeIfNeeded()
        guard let direction = splitDirection else { return }
        split.adjustSubviews()
        let minimumExtent = minimumViewportSizes.map(direction.extent(in:)).max() ?? 0
        if let position = splitGeometry(direction).position(
            for: dividerFraction, nativeMinimum: split.minPossiblePositionOfDivider(at: 0),
            nativeMaximum: split.maxPossiblePositionOfDivider(at: 0),
            minimumPaneExtent: TerminalPaneChrome.minimumPaneExtent(
                for: direction, viewportExtent: minimumExtent))
        {
            split.setPosition(position, ofDividerAt: 0)
        }
        chrome.layoutSubtreeIfNeeded()
    }

    private func splitGeometry(_ direction: SplitDirection) -> SplitDividerGeometry {
        SplitDividerGeometry(
            direction: direction, size: split.bounds.size, thickness: split.dividerThickness)
    }

    func removeSplitPane(_ terminal: NSView) {
        guard let pane = terminal.superview, pane.superview === split else { return }
        split.removeArrangedSubview(pane)
        split.adjustSubviews()
    }

    private func installContentViews() {
        titlebarBackground.translatesAutoresizingMaskIntoConstraints = false
        chrome.addSubview(titlebarBackground)
        split.isVertical = true
        split.dividerStyle = .paneSplitter
        split.translatesAutoresizingMaskIntoConstraints = false
        chrome.addSubview(split)
        let area = chrome.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            titlebarBackground.topAnchor.constraint(equalTo: chrome.topAnchor),
            titlebarBackground.bottomAnchor.constraint(equalTo: area.topAnchor),
            titlebarBackground.leadingAnchor.constraint(equalTo: chrome.leadingAnchor),
            titlebarBackground.trailingAnchor.constraint(equalTo: chrome.trailingAnchor),
            split.topAnchor.constraint(equalTo: area.topAnchor),
            split.bottomAnchor.constraint(equalTo: area.bottomAnchor),
            split.leftAnchor.constraint(equalTo: area.leftAnchor),
            split.rightAnchor.constraint(equalTo: area.rightAnchor),
        ])
    }
}

extension TerminalWindow {
    func showQuitTimeout(
        keyWindow: NSWindow? = NSApp.keyWindow,
        announce: @MainActor (NSWindow, String) -> Void = announceTerminalStatus
    ) {
        guard contentView === chrome else { return }
        // Detach the input views but keep the split geometry for a later quit attempt.
        makeFirstResponder(nil)
        let status = splitDirection == nil ? "This session is closed." : "Both sessions are closed."
        let label = NSTextField(
            wrappingLabelWithString:
                "Quit timed out. \(status)\nPress Command-N to open a new window.")
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        let notice = NSView(frame: chrome.frame)
        notice.addSubview(label)
        contentView = notice
        backgroundColor = .windowBackgroundColor
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: notice.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: notice.safeAreaLayoutGuide.centerYAnchor),
            label.widthAnchor.constraint(equalTo: notice.widthAnchor, constant: -32),
        ])
        if self === keyWindow { announce(self, label.stringValue) }
    }

    func applyTheme(_ theme: TerminalTheme) {
        guard self.theme != theme else { return }
        self.theme = theme
        titlebarBackground.needsDisplay = true
        split.needsDisplay = true
        (tab.accessoryView as? TerminalTabBadge)?.applyTheme(theme)
    }

    func setFocusedPane(_ view: NSView) {
        split.setFocusedPane(view)
    }

    func setTabBadge(_ content: TerminalTabBadgeContent?) {
        let badge = tab.accessoryView as? TerminalTabBadge
        guard badge?.content != content else { return }
        if let badge, let content {
            badge.update(content, theme: theme)
        } else {
            tab.accessoryView = content.map { TerminalTabBadge($0, theme: theme) }
        }
        subtitle = content?.label ?? ""
        updateTitlebar()
    }
}

extension NSWindow {
    var canRevealTerminalTab: Bool {
        attachedSheet == nil && tabGroup?.selectedWindow?.attachedSheet == nil
    }

    func revealTerminalTab() {
        tabGroup?.selectedWindow = self
        makeKeyAndOrderFront(nil)
    }
}

@MainActor
func announceTerminalStatus(in window: NSWindow, message: String) {
    NSAccessibility.post(
        element: window, notification: .announcementRequested,
        userInfo: [
            .announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
}
