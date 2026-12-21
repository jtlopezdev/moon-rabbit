// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

final class TerminalPanePickerCell: NSTableCellView {
    private let headline: NSTextField
    private let labels: [NSTextField]

    init(_ pane: TerminalPaneChoice) {
        headline = NSTextField(labelWithString: pane.title)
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
        labels = heading + details
        super.init(frame: .zero)
        let stack = makeStack(heading: heading, details: details)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    static func canRetitle(_ old: TerminalPaneChoice, _ new: TerminalPaneChoice) -> Bool {
        old.id == new.id && old.position == new.position && old.folder == new.folder
            && old.status == new.status && old.canReveal == new.canReveal
    }

    func updateTitle(_ title: String) {
        headline.stringValue = title
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            let color: NSColor =
                backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .textColor
            for label in labels { label.textColor = color }
        }
    }

    private func makeStack(heading: [NSTextField], details: [NSTextField]) -> NSStackView {
        let lines = [NSStackView(views: heading), NSStackView(views: details)]
        let stack = NSStackView(views: lines)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        for line in lines {
            line.trailingAnchor.constraint(lessThanOrEqualTo: stack.trailingAnchor).isActive = true
        }
        return stack
    }

    private static func detail(_ value: String) -> NSTextField {
        let label = NSTextField(labelWithString: value)
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        label.textColor = .textColor
        label.lineBreakMode = .byTruncatingMiddle
        return label
    }
}
