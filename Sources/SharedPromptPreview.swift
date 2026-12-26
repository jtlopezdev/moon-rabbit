// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Expand only on demand. Once open, editing changes only the question and run name,
/// keeping the potentially large numbered excerpt out of the typing path.
@MainActor
final class SharedPromptPreview: NSObject {
    typealias Style = SharedSelectionStyle
    static let lastPasteHelp = "Inspect the exact prompt last queued from this draft without Return"
    weak var reader: TerminalReading? {
        didSet { text.excerpt = reader?.textView }
    }
    let scroll = NSScrollView()
    private let text = SharedPromptText(usingTextLayoutManager: true)
    private let disclosure = SharingButton()
    private let history = SharingButton()
    private weak var headerRow: NSStackView?
    private weak var headerSurface: NSView?
    var buttons: [NSButton] { [disclosure, history] }
    private(set) var showingQueued = false
    private let height: CGFloat = 108
    private lazy var preferred = scroll.heightAnchor.constraint(equalToConstant: height)
    private var prefixLength = 0

    override init() {
        super.init()
        scroll.isHidden = true
        preferred.priority = .defaultHigh
        preferred.isActive = true
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 72).isActive = true
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = false
        text.enabledTextCheckingTypes = 0
        text.usesFindPanel = false
        text.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        text.textColor = Style.ink
        text.backgroundColor = Style.paper
        text.textContainerInset = NSSize(width: 14, height: 10)
        text.autoresizingMask = .width
        text.isVerticallyResizable = true
        text.textContainer?.widthTracksTextView = true
        text.setAccessibilityLabel("Exact prompt for agent")
        scroll.documentView = text
    }

    func header() -> NSView {
        labelDisclosure()
        setChevron(expanded: false)
        disclosure.contentTintColor = Style.ink
        disclosure.target = self
        disclosure.action = #selector(toggle)
        disclosure.setAccessibilityExpanded(false)
        history.title = "Last paste"
        history.controlSize = .small
        history.toolTip = Self.lastPasteHelp
        history.setAccessibilityHelp(Self.lastPasteHelp)
        history.target = self
        history.action = #selector(switchVersion)
        history.isHidden = true
        let row = Style.row([disclosure, NSView(), history], height: 36)
        let surface = Style.surface(Style.panel, containing: row)
        headerRow = row
        headerSurface = surface
        return surface
    }

    // Checking keeps the original disclosure in the same row as Edit and
    // Done. Prefer what actually left if the question has since changed.
    func placeInFooter(_ controls: NSStackView?) {
        guard let row = controls ?? headerRow, disclosure.superview !== row else { return }
        disclosure.removeFromSuperview()
        row.insertArrangedSubview(disclosure, at: 0)
        headerSurface?.isHidden = controls != nil
        setChevron(expanded: !scroll.isHidden)
        disclosure.cell?.wraps = false
        disclosure.setContentCompressionResistancePriority(.required, for: .horizontal)
        labelDisclosure()
    }

    private var inFooter: Bool { headerSurface?.isHidden == true }

    private func setChevron(expanded: Bool) {
        let symbol = expanded ? "chevron.down" : "chevron.right"
        disclosure.image =
            inFooter ? nil : NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        disclosure.imagePosition = inFooter ? .noImage : .imageLeading
        disclosure.controlSize = inFooter ? .small : .regular
        disclosure.isBordered = inFooter
    }

    private func labelDisclosure() {
        let last = showingQueued || (inFooter && !history.isHidden)
        let prompt = inFooter ? "Prompt" : "Exact prompt"
        disclosure.title = last ? "Last paste" : prompt
        disclosure.setAccessibilityLabel(last ? "Last paste" : "Exact prompt")
        disclosure.toolTip =
            last
            ? Self.lastPasteHelp
            : "Show the exact text Moon Rabbit copies or inserts"
        disclosure.setAccessibilityHelp(disclosure.toolTip)
    }

    @objc private func toggle() {
        if inFooter, scroll.isHidden { return inspectQueued() }
        if showingQueued { selectVersion(queued: false) }
        setExpanded(scroll.isHidden)
    }

    func collapseForCheck() {
        guard !scroll.isHidden else { return }
        if showingQueued { selectVersion(queued: false) }
        setExpanded(false, resizeHost: false)
    }

    private func setExpanded(_ expanding: Bool, resizeHost: Bool = true) {
        guard let window = disclosure.window, let reader, let sharing = reader.sharing else {
            return
        }
        if expanding {
            reader.sidebar?.panel?.beginInspection()
            let last = showingQueued || (inFooter && sharing.lastQueued != nil)
            text.setAccessibilityLabel(last ? "Last pasted prompt" : "Exact prompt for agent")
            let value = showingQueued ? sharing.lastQueued ?? sharing.snapshot : sharing.snapshot
            display(value)
        } else {
            if window.firstResponder === text { window.makeFirstResponder(reader.textView) }
            text.string = ""
        }
        disclosure.setAccessibilityExpanded(expanding)
        setChevron(expanded: expanding)
        scroll.isHidden = !expanding
        guard resizeHost else { return }
        if reader.sidebar != nil {
            reader.sidebar?.panel?.resizeReview()
            return
        }
        resize(window, expanding: expanding)
    }

}

extension SharedPromptPreview {
    private func resize(_ window: NSWindow, expanding: Bool) {
        let delta = expanding ? height : -height
        var frame = window.frame
        frame.size.height += delta
        frame.origin.y -= delta
        window.contentMinSize.height += delta
        window.setFrame(window.constrainFrameRect(frame, to: window.screen), display: true)
    }

    var extraHeight: CGFloat { scroll.isHidden ? 0 : height }

    func usePaneLayout(_ inPane: Bool) {
        preferred.constant = inPane ? DraftPaneLayout.previewHeight : height
        guard let font = text.font else { return }
        let line = ceil(font.ascender - font.descender + font.leading)
        let filled = DraftPaneLayout.wholeRows(in: preferred.constant, cell: line)
        let padding = inPane ? floor((preferred.constant - filled) / 2) : 10
        if text.textContainerInset.height != padding {
            text.textContainerInset.height = padding
        }
    }

    func questionChanged() {
        if showingQueued { selectVersion(queued: false) }
        refreshDestination()
    }

    func refreshDestination() {
        refreshHistory()
        guard !showingQueued, !scroll.isHidden, let draft = reader?.sharing?.snapshot else {
            return
        }
        let prefix = SharedExcerpt.questionPrefix(draft.question) + draft.runPrefix
        text.textStorage?.replaceCharacters(
            in: NSRange(location: 0, length: prefixLength), with: prefix)
        prefixLength = prefix.utf16.count
    }
}

extension SharedPromptPreview {
    private func display(_ draft: SharedDraft) {
        text.string = draft.prompt
        prefixLength =
            SharedExcerpt.questionPrefix(draft.question).utf16.count + draft.runPrefix.utf16.count
        text.scrollToBeginningOfDocument(nil)
    }

    func inspectQueued() {
        // The current text is already exact if no edit intervened.
        if history.isHidden {
            setExpanded(true)
        } else {
            switchVersion()
        }
    }

    func refreshHistory() {
        guard let draft = reader?.sharing, let previous = draft.lastQueued else {
            history.isHidden = true
            return
        }
        history.isHidden = draft.matches(previous)
    }

    @objc private func switchVersion() {
        guard let reader, let sharing = reader.sharing, let last = sharing.lastQueued,
            !history.isHidden, !sharing.isComposing
        else { return }
        reader.sidebar?.panel?.cancelReview()
        sharing.invalidateInsertion()
        selectVersion(queued: !showingQueued)
        if scroll.isHidden {
            setExpanded(true)
        } else {
            display(showingQueued ? last : sharing.snapshot)
        }
        scroll.scrollToVisible(scroll.bounds)
    }

    private func selectVersion(queued: Bool) {
        showingQueued = queued
        labelDisclosure()
        history.title = queued ? "Show current" : "Last paste"
        history.toolTip =
            queued ? "Return to this draft" : Self.lastPasteHelp
        history.setAccessibilityHelp(history.toolTip)
        text.setAccessibilityLabel(queued ? "Last pasted prompt" : "Exact prompt for agent")
        if reader?.sidebar?.panel?.mode != .checking {
            reader?.reportSharingStatus(queued ? "Last paste. Copy uses the current draft." : "")
        }
        reader?.sharing?.updateSizeWarning()
    }

    func retire() {
        reader = nil
        text.string = ""
        history.isHidden = true
    }
}
