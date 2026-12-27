// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Each surface resolves light and dark colors in its own window.
@MainActor
struct SharedSelectionStyle {
    let theme: TerminalTheme
    let ink: NSColor
    let paper: NSColor
    let panel: NSColor
    let rule: NSColor
    let muted: NSColor
    let highlight: NSColor
    let action: NSColor
    let review: NSColor
    let insert: NSColor
    let buttonText: NSColor

    init(_ theme: TerminalTheme) {
        self.theme = theme
        let palette = SharedSelectionPalette(theme.palette)
        ink = theme.foregroundColor
        paper = theme.backgroundColor
        action = theme.actionColor
        panel = theme.color(palette.panel)
        rule = theme.color(palette.rule)
        muted = theme.color(palette.muted)
        highlight = theme.color(palette.highlight)
        review = theme.color(palette.review)
        insert = theme.color(palette.insert)
        buttonText = theme.color(SharedSelectionPalette.buttonText)
    }

    static func statusFont(checking: Bool) -> NSFont {
        .systemFont(ofSize: 12, weight: checking ? .medium : .regular)
    }

    static func label(
        _ title: String, size: CGFloat = 12, color: NSColor,
        weight: NSFont.Weight = .regular
    ) -> NSTextField {
        let field = NSTextField(labelWithString: title)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        return field
    }

    static func row(_ views: [NSView], height: CGFloat) -> NSStackView {
        let row = NSStackView(views: views)
        row.spacing = 7
        row.edgeInsets = NSEdgeInsets(top: 0, left: 18, bottom: 0, right: 18)
        row.heightAnchor.constraint(equalToConstant: height).isActive = true
        return row
    }

    static func column(_ views: [NSView], spacing: CGFloat = 0) -> NSStackView {
        let column = NSStackView(views: views)
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = spacing
        for child in views {
            child.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        return column
    }

    static func surface(_ color: NSColor, containing view: NSView? = nil, radius: CGFloat = 0)
        -> NSBox
    {
        let box = NSBox()
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.borderWidth = 0
        box.cornerRadius = radius
        box.fillColor = color
        box.contentViewMargins = .zero
        if let view, let content = box.contentView {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: content.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: content.trailingAnchor),
                view.topAnchor.constraint(equalTo: content.topAnchor),
                view.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            ])
        }
        return box
    }

    static func line() -> NSBox {
        let line = surface(.clear)
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }
}

/// A short stripe marks the boundary between the editable question and its actions.
final class DraftRule: NSView {
    var style: SharedSelectionStyle {
        didSet { needsDisplay = true }
    }

    init(style: SharedSelectionStyle) {
        self.style = style
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let y = floor(bounds.midY)
        style.rule.setFill()
        NSRect(x: 0, y: y, width: bounds.width, height: 1).fill()
        for (x, width, color) in [
            (0, 22, style.review), (25, 8, style.insert), (36, 8, style.review),
        ] {
            color.setFill()
            for step in 0..<3 {
                NSRect(x: x + step, y: Int(y) + step - 1, width: width, height: 1).fill()
            }
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
}
