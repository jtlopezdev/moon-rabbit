import AppKit

@MainActor
final class TerminalWindow: NSWindow {
    static let defaultContentRect = NSRect(x: 0, y: 0, width: 720, height: 450)
    private(set) var theme: TerminalTheme = .moonRabbit
    private let chrome = NSView()
    private let titlebar = TerminalTitlebar()
    private var split: TerminalSplitView? { chrome.subviews.first as? TerminalSplitView }
    var onResponderFocused: ((NSView) -> Void)?
    var onOrderChange: (() -> Void)?

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        onOrderChange?()
    }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        super.makeKeyAndOrderFront(sender)
        onOrderChange?()
    }

    func canPollDirectoryTitle(isUnoccluded: @MainActor (NSWindow) -> Bool) -> Bool {
        // The selected window displays the directory titles of the whole tab group.
        let titleWindow =
            tabGroup?.isTabBarVisible == true ? tabGroup?.selectedWindow ?? self : self
        return titleWindow.isVisible && !titleWindow.isMiniaturized && isUnoccluded(titleWindow)
    }

    func setTerminalTitle(_ label: String, toolTip: String) {
        if title != label {
            title = label
            titlebar.update(title: title, subtitle: subtitle)
        }
        if tab.toolTip != toolTip { tab.toolTip = toolTip }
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
        installContent(TerminalPaneChrome(terminal: terminal))
    }

    func installSplit(left: NSView, right: NSView) {
        guard let leftPane = left.superview as? TerminalPaneChrome else { return }
        let split = TerminalSplitView(frame: leftPane.frame)
        split.isVertical = true
        split.dividerStyle = .paneSplitter
        leftPane.removeFromSuperview()
        for pane in [leftPane, TerminalPaneChrome(terminal: right)] {
            pane.translatesAutoresizingMaskIntoConstraints = true
            split.addArrangedSubview(pane)
        }
        installContent(split)
        chrome.layoutSubtreeIfNeeded()
        split.setPosition((split.bounds.width - split.dividerThickness) / 2, ofDividerAt: 0)
    }

    func removeSplit(keeping terminal: NSView) {
        guard let survivor = terminal.superview as? TerminalPaneChrome else { return }
        survivor.removeFromSuperview()
        split?.removeFromSuperview()
        installContent(survivor)
    }

    private func installContent(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        chrome.addSubview(view)
        let area = chrome.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: area.topAnchor),
            view.bottomAnchor.constraint(equalTo: area.bottomAnchor),
            view.leftAnchor.constraint(equalTo: area.leftAnchor),
            view.rightAnchor.constraint(equalTo: area.rightAnchor),
        ])
    }

    func applyTheme(_ theme: TerminalTheme) {
        guard self.theme != theme else { return }
        self.theme = theme
        split?.needsDisplay = true
        (tab.accessoryView as? TerminalTabBadge)?.applyTheme(theme)
    }

    func setFocusedPane(_ view: NSView) {
        split?.setFocusedPane(view)
    }

    func setTabIndicator(_ indicator: TerminalTabIndicator?) {
        guard (tab.accessoryView as? TerminalTabBadge)?.indicator != indicator else { return }
        tab.accessoryView = indicator.map { TerminalTabBadge($0, theme: theme) }
        subtitle = indicator?.label ?? ""
        titlebar.update(title: title, subtitle: subtitle)
    }
}
