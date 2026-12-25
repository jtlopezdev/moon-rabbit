// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Expand only on demand. Once open, editing changes only the question prefix,
/// keeping the potentially large numbered excerpt out of the typing path.
@MainActor
final class SharedPromptPreview: NSObject {
    typealias Style = SharedSelectionStyle
    weak var reader: TerminalReadingWindow?
    let scroll = NSScrollView()
    private let text = NSTextView(usingTextLayoutManager: true)
    private let disclosure = NSButton()
    private let height: CGFloat = 108
    private var prefixLength = 0

    override init() {
        super.init()
        scroll.isHidden = true
        let preferred = scroll.heightAnchor.constraint(equalToConstant: height)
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
        disclosure.title = "Agent interface"
        disclosure.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
        disclosure.imagePosition = .imageLeading
        disclosure.contentTintColor = Style.ink
        disclosure.isBordered = false
        disclosure.setAccessibilityLabel("Agent interface")
        disclosure.target = self
        disclosure.action = #selector(toggle)
        disclosure.toolTip = "Show the exact text Moon Rabbit copies or inserts"
        disclosure.setAccessibilityExpanded(false)
        let caption = Style.label("Exact prompt")
        let row = Style.row(
            [disclosure, NSView(), caption, Style.symbol("curlybraces")], height: 36)
        return Style.surface(Style.panel, containing: row)
    }

    @objc private func toggle() {
        guard let window = disclosure.window, let reader, let sharing = reader.sharing
        else { return }
        let expanding = scroll.isHidden
        if expanding {
            text.string = sharing.prompt
            prefixLength = SharedExcerpt.questionPrefix(sharing.question.stringValue).utf16.count
            text.scrollToBeginningOfDocument(nil)
        } else {
            if window.firstResponder === text { window.makeFirstResponder(reader.textView) }
            text.string = ""
        }
        disclosure.setAccessibilityExpanded(expanding)
        disclosure.image = NSImage(
            systemSymbolName: expanding ? "chevron.down" : "chevron.right",
            accessibilityDescription: nil)
        scroll.isHidden = !expanding
        if reader.sidebar != nil {
            sharing.hint.isHidden = expanding
            return
        }
        resize(window, expanding: expanding)
    }

    private func resize(_ window: NSWindow, expanding: Bool) {
        let delta = expanding ? height : -height
        var frame = window.frame
        frame.size.height += delta
        frame.origin.y -= delta
        window.contentMinSize.height += delta
        window.setFrame(window.constrainFrameRect(frame, to: window.screen), display: true)
    }

    func prepareForDetachment() {
        guard !scroll.isHidden, let reader else { return }
        reader.sharing?.hint.isHidden = false
        reader.contentMinSize.height += height
        reader.setContentSize(
            NSSize(width: reader.contentMinSize.width, height: reader.contentMinSize.height))
    }

    func update(question: String) {
        guard !scroll.isHidden else { return }
        let prefix = SharedExcerpt.questionPrefix(question)
        text.textStorage?.replaceCharacters(
            in: NSRange(location: 0, length: prefixLength), with: prefix)
        prefixLength = prefix.utf16.count
    }
}
