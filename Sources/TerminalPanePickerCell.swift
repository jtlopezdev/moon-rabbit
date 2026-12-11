// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

final class TerminalPanePickerCell: NSTableCellView {
    private let labels: [NSTextField]

    init(_ pane: TerminalPaneChoice) {
        let headline = NSTextField(labelWithString: pane.title)
        headline.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        headline.textColor = .textColor
        headline.lineBreakMode = .byTruncatingTail
        headline.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let heading = [headline] + [pane.position].compactMap { $0 }.map(Self.detail)
        let folder = pane.folder.map(Self.detail)
        folder?.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let state = pane.status.map { Self.detail($0.label) }
        let availability = pane.canReveal ? nil : Self.detail("Dialog open")
        let details = [state, folder, availability].compactMap { $0 }
        let question = pane.question.map(Self.questionLabel)
        let lines = [heading, details, [question].compactMap { $0 }].filter { !$0.isEmpty }
        labels = lines.flatMap { $0 }
        super.init(frame: .zero)
        let stack = makeStack(lines)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            let color: NSColor =
                backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .textColor
            for label in labels { label.textColor = color }
        }
    }

    private func makeStack(_ labels: [[NSTextField]]) -> NSStackView {
        let lines = labels.map { NSStackView(views: $0) }
        let stack = NSStackView(views: lines)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        for line in lines {
            line.trailingAnchor.constraint(lessThanOrEqualTo: stack.trailingAnchor).isActive = true
        }
        return stack
    }

    private static func questionLabel(_ value: String) -> NSTextField {
        let label = detail(value)
        label.cell?.usesSingleLineMode = true
        label.lineBreakMode = .byTruncatingTail
        label.toolTip = value
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    private static func detail(_ value: String) -> NSTextField {
        let label = NSTextField(labelWithString: value)
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        label.textColor = .textColor
        label.lineBreakMode = .byTruncatingMiddle
        return label
    }
}
