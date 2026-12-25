// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The two columns follow the appearance of their own window.
@MainActor
enum SharedSelectionStyle {
    static let ink = color(0x412d55, 0xf7e8fa)
    static let paper = color(0xf9edf6, 0x201d3b)
    static let panel = color(0xfffafe, 0x282443)
    static let rule = color(0xd9c8dd, 0x514964)
    static let muted = color(0x705c79, 0xc1b4d4)
    static let accent = color(0x6b419c, 0xd5b9ff)
    static let onAccent = color(0xfffaff, 0x271a42)
    static let highlight = color(0xe8d8f6, 0x45396a)
    static let success = color(0x146451, 0x8fdfc7)

    private static func color(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let value = appearance.usesDarkPalette ? dark : light
            return NSColor(
                srgbRed: CGFloat((value >> 16) & 255) / 255,
                green: CGFloat((value >> 8) & 255) / 255,
                blue: CGFloat(value & 255) / 255, alpha: 1)
        }
    }

    static func label(
        _ title: String, size: CGFloat = 12, color: NSColor = muted,
        weight: NSFont.Weight = .regular
    ) -> NSTextField {
        let field = NSTextField(labelWithString: title)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        return field
    }

    static func symbol(_ name: String, color: NSColor = muted) -> NSImageView {
        let view = NSImageView()
        view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        view.symbolConfiguration = .init(pointSize: 13, weight: .medium)
        view.contentTintColor = color
        view.setAccessibilityElement(false)
        return view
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

    static func line(vertical: Bool = false) -> NSBox {
        let line = surface(rule)
        let side = vertical ? line.widthAnchor : line.heightAnchor
        side.constraint(equalToConstant: 1).isActive = true
        return line
    }
}
