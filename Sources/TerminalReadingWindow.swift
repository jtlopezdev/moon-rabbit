// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Owns only a bounded, plain-text observation. A reader never follows a live pane.
@MainActor
final class TerminalReadingWindow: NSWindow {
    var sharing: TerminalSelectionSharing?
    weak var sidebar: TerminalSharingSidebar?
    var dockedView: NSView?
    var hostWindow: NSWindow { sidebar?.window ?? self }
    var readingView: NSView? { dockedView ?? contentView }
    let textView = KeptTextView(usingTextLayoutManager: true)
    let searchField = NSSearchField()
    let status = NSTextField(labelWithString: "")
    let previousButton = NSButton(title: "Previous", target: nil, action: nil)
    let nextButton = NSButton(title: "Next", target: nil, action: nil)
    private let log: TerminalRuntimeLog
    private let board: NSPasteboard
    private let announce: @MainActor (NSWindow, String) -> Void

    var hasTextSelection: Bool { textView.selectedRange().length > 0 }

    init(
        text: String, log: TerminalRuntimeLog, pasteboard: NSPasteboard = .general,
        title: String = "Kept Visible Text",
        announce: @escaping @MainActor (NSWindow, String) -> Void = announceTerminalStatus
    ) {
        self.log = log
        self.announce = announce
        board = pasteboard
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 740, height: 440),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false)
        self.title = title
        isReleasedWhenClosed = false
        isRestorable = false
        tabbingMode = .disallowed
        contentMinSize = NSSize(width: 340, height: 200)
        textView.reader = self
        contentView = makeContent(text)
        initialFirstResponder = textView
        hostWindow.makeFirstResponder(textView)
        center()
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
                announce(hostWindow, "Copy failed. The clipboard may be empty.")
                return ((), .writeFailed)
            }
            showStatus("")
            return ((), .writeAccepted)
        }
    }

    func find(_ sender: NSMenuItem) {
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
        if let range = sharing?.excerpt.range(for: searchField.stringValue) {
            revealCitation(searchField.stringValue, range: range)
            return .found
        }
        let match = wrappedMatch(backwards: backwards)
        guard match.location != NSNotFound else {
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            showStatus("No matches")
            announce(hostWindow, status.stringValue)
            return .noMatch
        }
        hostWindow.makeFirstResponder(textView)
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

extension TerminalReadingWindow: NSSearchFieldDelegate {
    func controlTextDidChange(_ notification: Notification) { showStatus("") }

    private func showStatus(_ message: String) {
        status.stringValue = message
        status.isHidden = message.isEmpty
        sharing?.privacy.isHidden = !message.isEmpty
    }

    func reportSharingStatus(_ message: String) {
        guard message != status.stringValue else { return }
        showStatus(message)
        if !message.isEmpty { announce(hostWindow, message) }
    }

    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector
    ) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            hostWindow.makeFirstResponder(self.textView)
            sharing?.search.isHidden = true
        case #selector(NSResponder.insertNewline(_:)):
            search(backwards: NSApp.currentEvent?.modifierFlags.contains(.shift) == true)
        default: return false
        }
        return true
    }

    private func makeContent(_ text: String) -> NSView {
        let view = NSView()
        let strip = makeSearchControls()
        let options = makeReadingOptions()
        let scroll = makeDocument(text)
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

    private func makeSearchControls() -> NSStackView {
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
        return NSStackView(views: [searchField, previousButton, nextButton])
    }

    private func makeDocument(_ text: String) -> NSScrollView {
        let scroll = NSScrollView(frame: contentLayoutRect)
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
