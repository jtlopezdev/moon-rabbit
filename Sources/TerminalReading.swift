// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// One retained reading, independent of its host. Only an explicit sharing
/// action supplies a draft. Its text and controls survive every presentation.
@MainActor
final class TerminalReading: NSObject {
    enum Content {
        case kept(String, title: String)
        case shared(TerminalSelectionSharing)
    }

    let title: String
    let sharing: TerminalSelectionSharing?
    weak var sidebar: TerminalSharingSidebar?
    weak var owner: TerminalReadingWindows?
    var hostWindow: NSWindow? { sidebar?.window ?? textView.window }
    private(set) var view = NSView()
    let textView = KeptTextView(usingTextLayoutManager: true)
    let searchField = NSSearchField()
    let status = NSTextField(labelWithString: "")
    let previousButton = NSButton(title: "Previous", target: nil, action: nil)
    let nextButton = NSButton(title: "Next", target: nil, action: nil)
    private let log: TerminalRuntimeLog
    private let board: NSPasteboard
    private let post: @MainActor (NSWindow, String) -> Void

    var hasTextSelection: Bool { textView.selectedRange().length > 0 }

    init(
        _ content: Content, log: TerminalRuntimeLog, pasteboard: NSPasteboard,
        announce: @escaping @MainActor (NSWindow, String) -> Void = announceTerminalStatus
    ) {
        self.log = log
        post = announce
        board = pasteboard
        let text: String
        switch content {
        case .kept(let value, let label):
            (text, title, sharing) = (value, label, nil)
        case .shared(let draft):
            (text, title, sharing) = (draft.excerpt.text, "Shared Selection", draft)
        }
        super.init()
        textView.reader = self
        sharing?.reader = self
        sharing?.disclosure.reader = self
        view = makeContent(text)
        sharing?.updateSizeWarning()
    }

    func close() { owner?.close(self) }

    private func announce(_ message: String) {
        if let hostWindow { post(hostWindow, message) }
    }

    func copySelection() {
        log.measure(.readerCopy) {
            guard hasTextSelection else { return ((), .noSelection) }
            let text = textView.string as NSString
            let selection = textView.selectedRanges.map { text.substring(with: $0.rangeValue) }
                .joined(separator: "\n")
            guard !selection.isEmpty else { return ((), .emptySelection) }
            board.clearContents()
            guard board.setString(selection, forType: .string) else {
                showStatus("Copy failed")
                announce("Copy failed. The clipboard may be empty.")
                return ((), .writeFailed)
            }
            showStatus("")
            return ((), .writeAccepted)
        }
    }

    func find(_ sender: NSMenuItem) {
        defer { sidebar?.panel?.resizeReview() }
        switch sender.tag {
        case Int(NSFindPanelAction.next.rawValue): next()
        case Int(NSFindPanelAction.previous.rawValue): previous()
        case Int(NSFindPanelAction.setFindString.rawValue):
            guard hasTextSelection else { return }
            searchField.stringValue = (textView.string as NSString).substring(
                with: textView.selectedRange())
            showStatus("")
            sharing?.search.isHidden = false
            searchField.selectText(nil)
        default:
            sharing?.search.isHidden = false
            searchField.selectText(nil)
        }
    }

    @objc private func next() { search(backwards: false) }
    @objc private func previous() { search(backwards: true) }

    private func search(backwards: Bool) {
        log.measure(.readerFind) { ((), selectMatch(backwards: backwards)) }
    }

    private func selectMatch(backwards: Bool) -> TerminalRuntimeLog.Outcome {
        showStatus("")
        guard !searchField.stringValue.isEmpty else {
            sharing?.search.isHidden = false
            searchField.selectText(nil)
            return .unavailable
        }
        if let citation = sharing?.excerpt.resolve(searchField.stringValue) {
            revealCitation(citation)
            return .found
        }
        let match = wrappedMatch(backwards: backwards)
        guard match.location != NSNotFound else {
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            showStatus("No matches")
            announce(status.stringValue)
            return .noMatch
        }
        hostWindow?.makeFirstResponder(textView)
        textView.setSelectedRange(match)
        textView.scrollRangeToVisible(match)
        return .found
    }

    private func wrappedMatch(backwards: Bool) -> NSRange {
        let text = textView.string as NSString
        let query = searchField.stringValue
        let options: NSString.CompareOptions = backwards ? [.literal, .backwards] : .literal
        let selection = textView.selectedRange()
        let range =
            backwards
            ? NSRange(location: 0, length: selection.location)
            : NSRange(location: NSMaxRange(selection), length: text.length - NSMaxRange(selection))
        let match = text.range(of: query, options: options, range: range)
        return match.location == NSNotFound ? text.range(of: query, options: options) : match
    }
}

extension TerminalReading: NSSearchFieldDelegate {
    func controlTextDidChange(_ notification: Notification) { showStatus("") }

    private func showStatus(_ message: String) {
        status.setAccessibilityLabel(nil)
        status.stringValue = message
        status.isHidden = message.isEmpty
        sharing?.privacy.isHidden = !message.isEmpty
    }

    func reportSharingStatus(
        _ message: String, repeatAnnouncement: Bool = false, visible: String? = nil
    ) {
        guard repeatAnnouncement || message != status.stringValue else { return }
        showStatus(visible ?? message)
        if visible != nil { status.setAccessibilityLabel(message) }
        if !message.isEmpty { announce(message) }
    }

    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector
    ) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            hostWindow?.makeFirstResponder(self.textView)
            sharing?.search.isHidden = true
            sidebar?.panel?.resizeReview()
        case #selector(NSResponder.insertNewline(_:)):
            search(backwards: NSApp.currentEvent?.modifierFlags.contains(.shift) == true)
        default: return false
        }
        return true
    }

    private func makeContent(_ text: String) -> NSView {
        configureSearchControls()
        let scroll = makeDocument(text)
        if let sharing { return sharing.layout(in: self, scroll: scroll) }
        let view = NSView()
        let strip = NSStackView(views: [searchField, previousButton, nextButton])
        let options = makeReadingOptions()
        for child in [strip, options, scroll] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        NSLayoutConstraint.activate([
            strip.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            strip.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            strip.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
            options.leadingAnchor.constraint(equalTo: strip.leadingAnchor),
            options.trailingAnchor.constraint(equalTo: strip.trailingAnchor),
            options.topAnchor.constraint(equalTo: strip.bottomAnchor, constant: 8),
            scroll.topAnchor.constraint(equalTo: options.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        return view
    }

    private func configureSearchControls() {
        searchField.cell = KeptSearchCell(textCell: "")
        searchField.isBezeled = true
        searchField.isEditable = true
        searchField.delegate = self
        searchField.sendsWholeSearchString = true
        searchField.placeholderString = "Find in kept text"
        searchField.cell?.setAccessibilityLabel("Find in kept text")
        searchField.maximumRecents = 0
        searchField.recentsAutosaveName = nil
        searchField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        searchField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.textColor = .textColor
        status.backgroundColor = .windowBackgroundColor
        status.drawsBackground = true
        showStatus("")
        previousButton.target = self
        previousButton.action = #selector(previous)
        nextButton.target = self
        nextButton.action = #selector(next)
    }

    private func makeDocument(_ text: String) -> NSScrollView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 340, height: 200))
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        textView.frame = scroll.contentView.bounds
        textView.autoresizingMask = .width
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.isRichText = false
        textView.isEditable = false
        textView.isSelectable = true
        textView.enabledTextCheckingTypes = 0
        textView.usesFindBar = false
        textView.usesFindPanel = false
        textView.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        textView.setAccessibilityLabel(String(title.prefix(1)) + title.dropFirst().lowercased())
        textView.string = text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        scroll.documentView = textView
        return scroll
    }
}
