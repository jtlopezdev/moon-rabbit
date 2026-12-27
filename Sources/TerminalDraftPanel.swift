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
    private(set) var bar: NSBox?
    var style: SharedSelectionStyle
    weak var barTitle: NSTextField?
    weak var insertSurface: NSBox?
    private var confirmation: Task<Void, Never>?
    private weak var priorDraft: TerminalReading?
    private(set) var keepsAnswerTop = false
    private(set) var mode = DraftPaneLayout.Mode.editing
    var expanded: Bool { mode != .collapsed }
    var approval: TerminalDraftApproval?
    var preflight: Task<Void, Never>?
    var visit: EvidenceVisit?
    weak var insertButton: NSButton?

    init(sidebar: TerminalSharingSidebar, terminal: NSView) {
        self.sidebar = sidebar
        self.terminal = terminal
        style = SharedSelectionStyle((terminal.window as? TerminalWindow)?.theme ?? .moonRabbit)
        super.init(frame: .zero)
        sidebar.panel = self
        backgroundColor = style.panel
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        documentView = document
        document.addSubview(sidebar)
        _ = placement(in: terminal.superview?.bounds.size ?? terminal.frame.size)
        setAccessibilityLabel("Draft review")
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        confirmation?.cancel()
        preflight?.cancel()
    }

    private var terminalHasFocus: Bool {
        guard let view = window?.firstResponder as? NSView, let terminal else { return false }
        return view === terminal || view.isDescendant(of: terminal)
    }

    private func layoutForSize(_ size: NSSize, opening: Bool = false) -> DraftPaneLayout {
        if let visit, !opening {
            return DraftPaneLayout(
                size: size, mode: .checking, preview: false, find: !visit.search.isHidden,
                selection: (3, false))
        }
        let draft = sidebar.current?.sharing
        return DraftPaneLayout(
            size: size, mode: opening ? .editing : mode,
            preview: draft?.disclosure.scroll.isHidden == false,
            find: draft?.search.isHidden == false,
            selection: (draft?.excerpt.lineCount ?? 1, sidebar.hasMultipleReadings))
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
        let parts = frame.divided(atDistance: mode.barHeight, from: .minYEdge)
        if document.frame != frame { document.frame = frame }
        bar?.frame = parts.slice
        if let visit {
            visit.reader?.view.frame = frame
        } else if expanded && sidebar.frame != parts.remainder {
            sidebar.frame = parts.remainder
        }
        return layout
    }

    func resizeReview() {
        guard let chrome = superview else { return }
        // NSStackView detaches hidden rows on its next constraints pass.
        // Release their minimum heights before the document shrinks.
        let nextHeight = layoutForSize(chrome.bounds.size).document.height - mode.barHeight
        if expanded && nextHeight < sidebar.frame.height {
            sidebar.updateConstraintsForSubtreeIfNeeded()
        }
        _ = placement(in: chrome.bounds.size)
        chrome.needsLayout = true
        chrome.layoutSubtreeIfNeeded()
    }

    func prepareFocus(_ responder: NSResponder?) {
        guard let view = responder as? NSView, let terminal else { return }
        visit?.yieldToPane(view)
        if view !== terminal && view !== insertButton { cancelReview() }
        guard view === terminal || view.isDescendant(of: terminal) else { return }
        if keepsAnswerTop {
            finishCheck()
        } else if terminal.isHidden {
            collapse()
        }
    }

    @objc func cancelReview() {
        guard approval != nil || preflight != nil else { return }
        updateDestination()
    }

    private func retireReview() {
        preflight?.cancel()
        preflight = nil
        guard let approval else { return }
        self.approval = nil
        approval.reading?.reportSharingStatus("Review again before inserting.")
    }

    func beginInspection() {
        // Give the reading focus before a taller disclosure could hide the
        // current recipient. A genuine resize still protects live typing.
        if terminalHasFocus || approval != nil || preflight != nil {
            window?.makeFirstResponder(sidebar.current?.textView)
        }
    }

}

extension TerminalDraftPanel {
    func expand() {
        endVisit()
        priorDraft = nil
        keepsAnswerTop = false
        retireReview()
        mode = .editing
        prepareToMount()
        sidebar.current?.sharing?.displayCheck(false)
        sidebar.isHidden = false
        if terminalHasFocus { window?.makeFirstResponder(sidebar.current?.textView) }
        updateDestination()
    }

    func updateDestination() {
        if visit != nil { return finishCheck() }
        retireReview()
        sidebar.current?.sharing?.disclosure.usePaneLayout(true)
        sidebar.current?.sharing?.configureDestination(sidebar.recipient)
        guard expanded else { return collapse() }
        if mode == .editing { showBar(editorBar()) }
    }

    func collapse(_ status: String? = nil, resize: Bool = true, pasteQueued: Bool = false) {
        endVisit()
        priorDraft = nil
        keepsAnswerTop = false
        retireReview()
        mode = .collapsed
        sidebar.isHidden = true
        let label = barLabel(status ?? collapsedTitle)
        showBar(compactBar(label), resize: resize)
        if pasteQueued { confirmPaste(in: label) }
    }

    // Only the local acknowledgement expires. Do not replace the focused
    // controls, infer submission, or watch the terminal for a response.
    private func confirmPaste(in label: NSTextField) {
        let resting = label.stringValue
        label.stringValue = "Paste queued"
        confirmation = Task { [weak label] in
            do {
                try await Task.sleep(for: .seconds(2))
            } catch { return }
            guard !Task.isCancelled else { return }
            label?.stringValue = resting
        }
    }

    func checkCitation(from previous: TerminalReading? = nil, keepingTop: Bool = false) {
        endVisit()
        if mode != .checking { priorDraft = previous }
        keepsAnswerTop = keepingTop
        retireReview()
        sidebar.isHidden = false
        if terminalHasFocus { window?.makeFirstResponder(sidebar.current?.textView) }
        sidebar.current?.sharing?.displayCheck(true)
        mode = .checking
        showBar(nil)
    }

    // Checking is a visit. Only Edit Draft chooses the cited reading for
    // editing. A closed or detached draft must never be remounted here.
    func finishCheck() {
        guard mode == .checking else { return }
        keepsAnswerTop = false
        if let priorDraft, priorDraft !== sidebar.current, priorDraft.sidebar === sidebar {
            sidebar.show(priorDraft, presentation: .keep)
        }
        collapse()
    }

    func check(_ visit: EvidenceVisit, restoring passage: EvidencePassage? = nil) {
        if expanded { collapse(resize: false) }
        self.visit = visit
        mode = .checking
        showBar(nil)
        if let passage { visit.open(passage) } else { visit.begin() }
    }

    func showBar(_ view: NSBox?, resize: Bool = true) {
        confirmation?.cancel()
        confirmation = nil
        bar?.removeFromSuperview()
        bar = view
        if let view {
            view.frame =
                document.bounds.divided(atDistance: DraftPaneLayout.bar, from: .minYEdge).slice
            document.addSubview(view)
        }
        if resize { resizeReview() }
        contentView.scroll(to: .zero)
    }

}
