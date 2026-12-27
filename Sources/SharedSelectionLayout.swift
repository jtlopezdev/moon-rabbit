// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalSelectionSharing {
    func layout(in reader: TerminalReading, scroll: NSScrollView) -> NSView {
        configureChoices()
        configureSearch(reader)
        configureReference(for: reader.textView)
        let excerptView = reading(reader.textView, scroll: scroll)
        let tools = toolbar(reader)
        standaloneTools = tools
        splitTools.isHidden = true
        let views = Style.column([
            choices, tools, splitTools, search, excerptView, composer(), footer(reader),
            promptRule, disclosure.header(), disclosure.scroll, bottomRule,
        ])
        return Style.surface(.clear, containing: views)
    }

    private func configureChoices() {
        choices.isHidden = true
        choices.controlSize = .small
        choices.setAccessibilityLabel("Shared selections")
        choices.target = self
        choices.action = #selector(chooseDraft)
        choices.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    func showChoiceNumber(_ position: Int) {
        // Keep the full, disambiguated menu titles without repeating the
        // question and identifier above the field while the person types.
        guard let cell = choices.cell as? NSPopUpButtonCell else { return }
        let label = "Draft \(position) of \(choices.numberOfItems)"
        cell.usesItemFromMenu = false
        cell.menuItem = NSMenuItem(title: label, action: nil, keyEquivalent: "")
        choices.setAccessibilityValue(label)
    }

    private func icon(_ name: String, label: String, action: Selector) -> NSButton {
        let button = NSButton(title: label, target: self, action: action)
        button.isBordered = false
        button.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        button.imagePosition = .imageOnly
        button.setAccessibilityLabel(label)
        button.toolTip = label
        button.widthAnchor.constraint(equalToConstant: 22).isActive = true
        return button
    }

    private func toolbar(_ reader: TerminalReading) -> NSView {
        let find = icon(
            "magnifyingglass", label: "Find text or a reference", action: #selector(toggleFind))
        let source = icon(
            "arrow.up.forward.square", label: sourceTitle, action: #selector(reveal))
        let close = icon("xmark", label: "Close Shared Selection", action: #selector(closeDraft))
        let wrap = reader.makeWrapButton()
        wrapButton = wrap
        wrap.setAccessibilityLabel("Wrap lines")
        wrap.toolTip = "Wrap lines"
        wrap.image = NSImage(
            systemSymbolName: "text.line.first.and.arrowtriangle.forward",
            accessibilityDescription: nil)
        wrap.imagePosition = .imageOnly
        wrap.setButtonType(.pushOnPushOff)
        wrap.isBordered = false
        let title = Style.label(label, size: 13, color: style.ink, weight: .semibold)
        toolbarTitle = title
        toolbarIcons = [reference, wrap, find, source, close]
        return Style.row([title, NSView()] + toolbarIcons, height: 40)
    }

    private func configureSearch(_ reader: TerminalReading) {
        let field = reader.searchField
        field.placeholderString = "Find text or a reference"
        field.cell?.setAccessibilityLabel("Find text or a reference")
        search.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 4, right: 16)
        reader.useFindArrows()
        for view in [field, reader.previousButton, reader.nextButton] {
            search.addArrangedSubview(view)
        }
        search.isHidden = true
    }

    private func formatExcerpt(_ text: NSTextView) {
        text.backgroundColor = .clear
        text.textContainerInset = NSSize(width: 9, height: 10)
        let paragraph = NSMutableParagraphStyle()
        // Separate source lines, keeping a soft continuation with its text.
        paragraph.paragraphSpacing = 2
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
            frame.topAnchor.constraint(equalTo: body.topAnchor, constant: 5),
            frame.bottomAnchor.constraint(equalTo: body.bottomAnchor, constant: -3),
        ])
        return body
    }
}

extension TerminalSelectionSharing {
    private func footer(_ reader: TerminalReading) -> NSView {
        reader.status.font = Style.statusFont(checking: false)
        reader.status.lineBreakMode = .byTruncatingTail
        reader.status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        configureCheckControls()
        return Style.row([privacy, reader.status, NSView(), checkControls], height: 34)
    }

    private func composer() -> NSView {
        actionRule.heightAnchor.constraint(equalToConstant: 5).isActive = true
        let fields = Style.column([question, actionRule, actions.makeRow(self)], spacing: 3)
        let container = NSView()
        composerView = container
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

}

extension TerminalReading {
    func useFindArrows() {
        for button in [previousButton, nextButton] {
            let icon = button === previousButton ? "chevron.up" : "chevron.down"
            button.setAccessibilityLabel(button.title)
            button.toolTip = button.title
            button.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            button.imagePosition = .imageOnly
            button.controlSize = .small
        }
    }

    // Recolor in place. Remounting the reading would discard the field editor,
    // disturb the selection and cancel a pending review.
    func applyStyle(_ style: SharedSelectionStyle) {
        (view as? NSBox)?.fillColor = style.panel
        textView.textColor = style.ink
        status.textColor = style.ink
        if let sharing {
            sharing.applyStyle(style, in: self)
        } else {
            textView.backgroundColor = style.paper
            textView.enclosingScrollView?.backgroundColor = style.paper
        }
    }
}

extension TerminalSelectionSharing {
    func applyStyle(_ style: Style, in reader: TerminalReading) {
        self.style = style
        reader.textView.needsDisplay = true
        reader.status.backgroundColor = style.panel
        toolbarTitle?.textColor = style.ink
        for button in toolbarIcons { button.contentTintColor = style.action }
        privacy.textColor = style.muted
        question.textColor = style.ink
        question.placeholderAttributedString = NSAttributedString(
            string: "Ask a question (optional)",
            attributes: [
                .foregroundColor: style.muted,
                .font: NSFont.systemFont(ofSize: 15, weight: .medium),
            ])
        promptRule.fillColor = style.rule
        bottomRule.fillColor = style.rule
        actionRule.style = style
        disclosure.applyStyle(style)
        actions.refreshColors()
    }
}
