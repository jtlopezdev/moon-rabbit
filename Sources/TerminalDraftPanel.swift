// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

private final class DraftDocument: NSView {
    override var isFlipped: Bool { true }
}

/// An alternate host for the same sidebar. The terminal remains mounted as
/// its sibling. In compact review only the document participates in hit testing.
@MainActor
final class TerminalDraftPanel: NSScrollView {
    let sidebar: TerminalSharingSidebar
    weak var terminal: NSView?
    private let document = DraftDocument()
    private var bar: NSView?
    private(set) var expanded = true
    var approval: TerminalDraftApproval?
    weak var insertButton: NSButton?

    init(sidebar: TerminalSharingSidebar, terminal: NSView) {
        self.sidebar = sidebar
        self.terminal = terminal
        super.init(frame: .zero)
        sidebar.panel = self
        backgroundColor = SharedSelectionStyle.panel
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        documentView = document
        document.addSubview(sidebar)
        _ = placement(in: terminal.superview?.bounds.size ?? terminal.frame.size)
        setAccessibilityLabel("Draft review")
    }

    required init?(coder: NSCoder) { nil }

    private var terminalHasFocus: Bool {
        guard let view = window?.firstResponder as? NSView, let terminal else { return false }
        return view === terminal || view.isDescendant(of: terminal)
    }

    private func layoutForSize(_ size: NSSize, opening: Bool = false) -> DraftPaneLayout {
        let draft = sidebar.current?.sharing
        return DraftPaneLayout(
            size: size, expanded: opening || expanded,
            preview: draft?.disclosure.scroll.isHidden == false,
            find: draft?.search.isHidden == false, multiple: sidebar.hasMultipleReadings)
    }

    func prepareToMount() {
        guard let chrome = superview else { return }
        // Switching readings can restore an already expanded disclosure.
        // Reserve its size before activating the restored view's constraints.
        let layout = layoutForSize(chrome.bounds.size, opening: true)
        sidebar.setFrameSize(
            NSSize(
                width: layout.document.width, height: layout.document.height - DraftPaneLayout.bar))
    }

    func placement(in size: NSSize) -> DraftPaneLayout {
        var layout = layoutForSize(size)
        if !layout.showsTerminal && terminalHasFocus {
            // A resize must never leave a hidden PTY receiving keystrokes.
            // We are already laying out the chrome, so install only the bar.
            collapse(resize: false)
            layout = layoutForSize(size)
        }
        let frame = NSRect(origin: .zero, size: layout.document)
        let parts = frame.divided(atDistance: DraftPaneLayout.bar, from: .minYEdge)
        if document.frame != frame { document.frame = frame }
        bar?.frame = parts.slice
        if expanded && sidebar.frame != parts.remainder { sidebar.frame = parts.remainder }
        return layout
    }

    func resizeReview() {
        guard let chrome = superview else { return }
        // NSStackView detaches hidden rows on its next constraints pass.
        // Release their minimum heights before the document shrinks.
        if layoutForSize(chrome.bounds.size).document.height < document.frame.height {
            sidebar.updateConstraintsForSubtreeIfNeeded()
        }
        _ = placement(in: chrome.bounds.size)
        chrome.needsLayout = true
        chrome.layoutSubtreeIfNeeded()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if expanded, modifiers == [.command, .option], event.charactersIgnoringModifiers == "l",
            let wrap = sidebar.focused?.sharing?.wrapButton
        {
            wrap.performClick(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    func prepareFocus(_ responder: NSResponder?) {
        guard let view = responder as? NSView, let terminal else { return }
        if view !== terminal && view !== insertButton { cancelReview() }
        if terminal.isHidden && (view === terminal || view.isDescendant(of: terminal)) {
            collapse()
        }
    }

    @objc func cancelReview() {
        guard approval != nil else { return }
        updateDestination()
    }

    private func retireReview() {
        guard let approval else { return }
        self.approval = nil
        approval.reading?.reportSharingStatus("Review again before inserting.")
    }

    func beginInspection() {
        // Give the reading focus before a taller disclosure could hide the
        // current recipient. A genuine resize still protects live typing.
        if terminalHasFocus || approval != nil {
            window?.makeFirstResponder(sidebar.current?.textView)
        }
    }

    func expand() {
        retireReview()
        expanded = true
        sidebar.isHidden = false
        if terminalHasFocus { window?.makeFirstResponder(sidebar.current?.textView) }
        updateDestination()
    }

    func updateDestination() {
        retireReview()
        sidebar.current?.sharing?.disclosure.usePaneLayout(true)
        sidebar.current?.sharing?.configureDestination(sidebar.recipient)
        guard expanded else { return collapse() }
        showBar(editorBar())
    }

    func collapse(_ status: String? = nil, resize: Bool = true) {
        retireReview()
        expanded = false
        sidebar.isHidden = true
        let title = status ?? sidebar.recipient?.position ?? "Disconnected"
        showBar(compactBar(title), resize: resize)
    }

    func showBar(_ view: NSView, resize: Bool = true) {
        bar?.removeFromSuperview()
        bar = view
        view.frame = document.bounds.divided(atDistance: DraftPaneLayout.bar, from: .minYEdge).slice
        document.addSubview(view)
        if resize { resizeReview() }
        contentView.scroll(to: .zero)
    }

    @objc func showTerminal() {
        guard let terminal, let window else { return }
        collapse()
        window.makeFirstResponder(terminal)
    }

    @objc func showEvidence() {
        guard let reader = sidebar.current else { return }
        expand()
        window?.makeFirstResponder(reader.textView)
        reader.textView.scrollRangeToVisible(reader.textView.selectedRange())
    }

}
