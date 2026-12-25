// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalSelectionSharing {
    func layout(in reader: TerminalReadingWindow, scroll: NSScrollView) -> NSView {
        configureSearch(reader)
        configureReference(for: reader.textView)
        let excerptView = reading(reader.textView, scroll: scroll)
        let views = Style.column([
            header(), toolbar(reader), search, excerptView, composer(), footer(reader),
            Style.line(), disclosure.header(), disclosure.scroll,
        ])
        return Style.surface(Style.panel, containing: views)
    }

    private func header() -> NSView {
        choices.isHidden = true
        choices.controlSize = .small
        choices.setAccessibilityLabel("Shared selections")
        choices.target = self
        choices.action = #selector(chooseDraft)
        choices.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let close = icon("xmark", label: "Close Shared Selection", action: #selector(closeDraft))
        return Style.row(
            [
                Style.symbol("rectangle.split.2x1", color: Style.ink),
                Style.label("Agent", size: 13, color: Style.ink, weight: .semibold),
                NSView(), choices, stage, close,
            ], height: SharingWindowGeometry.header)
    }

    private func icon(_ name: String, label: String, action: Selector) -> NSButton {
        let button = NSButton(title: label, target: self, action: action)
        button.isBordered = false
        button.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        button.imagePosition = .imageOnly
        button.contentTintColor = Style.accent
        button.setAccessibilityLabel(label)
        button.toolTip = label
        button.widthAnchor.constraint(equalToConstant: 22).isActive = true
        return button
    }

    private func toolbar(_ reader: TerminalReadingWindow) -> NSView {
        let find = icon(
            "magnifyingglass", label: "Find text or a reference", action: #selector(toggleFind))
        let source = icon(
            "arrow.up.forward.square", label: "Show in Terminal", action: #selector(reveal))
        let count =
            excerpt.lineCount == 1 ? "1 selected line" : "\(excerpt.lineCount) selected lines"
        let wrap = reader.makeWrapButton()
        wrap.setAccessibilityLabel("Wrap lines")
        wrap.toolTip = "Wrap lines"
        wrap.image = NSImage(
            systemSymbolName: "text.line.first.and.arrowtriangle.forward",
            accessibilityDescription: nil)
        wrap.imagePosition = .imageOnly
        wrap.setButtonType(.pushOnPushOff)
        wrap.isBordered = false
        wrap.contentTintColor = Style.accent
        return Style.row(
            [
                Style.symbol("selection.pin.in.out", color: Style.accent),
                Style.label(count, color: Style.accent, weight: .medium), NSView(), reference, wrap,
                find, source,
            ], height: 30)
    }

    private func configureSearch(_ reader: TerminalReadingWindow) {
        let field = reader.searchField
        field.placeholderString = "Find text or a reference"
        field.cell?.setAccessibilityLabel("Find text or a reference")
        search.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 4, right: 16)
        for button in [reader.previousButton, reader.nextButton] {
            let icon = button === reader.previousButton ? "chevron.up" : "chevron.down"
            button.setAccessibilityLabel(button.title)
            button.toolTip = button.title
            button.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            button.imagePosition = .imageOnly
            button.controlSize = .small
        }
        for view in [field, reader.previousButton, reader.nextButton] {
            search.addArrangedSubview(view)
        }
        search.isHidden = true
    }

    private func formatExcerpt(_ text: NSTextView) {
        text.backgroundColor = .clear
        text.textColor = Style.ink
        text.textContainerInset = NSSize(width: 9, height: 10)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        text.textStorage?.addAttribute(
            .paragraphStyle, value: paragraph,
            range: NSRange(location: 0, length: text.string.utf16.count))
    }

    private func reading(_ text: NSTextView, scroll: NSScrollView) -> NSView {
        scroll.drawsBackground = false
        formatExcerpt(text)
        let frame = Style.surface(.clear, containing: scroll)
        let body = NSView()
        if excerpt.lineCount < 5 {
            let compact = body.heightAnchor.constraint(equalToConstant: 118)
            compact.priority = .defaultLow
            compact.isActive = true
        }
        body.heightAnchor.constraint(greaterThanOrEqualToConstant: 68).isActive = true
        frame.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(frame)
        NSLayoutConstraint.activate([
            frame.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 16),
            frame.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -16),
            frame.topAnchor.constraint(equalTo: body.topAnchor, constant: 8),
            frame.bottomAnchor.constraint(equalTo: body.bottomAnchor, constant: -6),
        ])
        return body
    }
}

extension TerminalSelectionSharing {
    private func footer(_ reader: TerminalReadingWindow) -> NSView {
        reader.status.font = .systemFont(ofSize: 12)
        reader.status.textColor = Style.ink
        reader.status.backgroundColor = Style.panel
        return Style.row(
            [Style.symbol("checkmark.shield"), privacy, reader.status, NSView()], height: 34)
    }

    private func composer() -> NSView {
        hint.textColor = Style.ink
        hint.font = .systemFont(ofSize: 13)
        let fields = Style.column(
            [
                Style.label("Your question"), question, Style.line(), hint, NSView(), actions(),
            ], spacing: 5)
        let container = NSView()
        fields.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(fields)
        NSLayoutConstraint.activate([
            fields.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 19),
            fields.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -19),
            fields.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            fields.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2),
        ])
        return container
    }

    private func actions() -> NSView {
        let copy = SharingButton(
            title: "Copy for Agent", target: self, action: #selector(copyForAgent))
        copy.keyEquivalent = "\r"
        copy.keyEquivalentModifierMask = .command
        copy.toolTip = "Copy the question and numbered lines (⌘Return)"
        copy.isBordered = false
        copy.attributedTitle = NSAttributedString(
            string: copy.title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: Style.onAccent,
            ])
        let primary = Style.surface(Style.accent, containing: copy, radius: 8)
        primary.widthAnchor.constraint(equalToConstant: 146).isActive = true
        primary.heightAnchor.constraint(equalToConstant: 34).isActive = true
        return NSStackView(views: [primary, NSView()])
    }
}

/// A docked control must not claim shortcuts addressed to a live pane.
final class SharingButton: NSButton {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let sidebar = (window as? TerminalWindow)?.sharingSidebar, sidebar.focused == nil {
            return false
        }
        return super.performKeyEquivalent(with: event)
    }
}
