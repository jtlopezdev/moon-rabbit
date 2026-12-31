// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Keep the system text and background colors together over translucent panels.
final class TerminalTextLabel: NSTextField {
    override var allowsVibrancy: Bool { false }

    static func wrapping(_ text: String) -> TerminalTextLabel {
        let label = TerminalTextLabel(labelWithString: text)
        label.textColor = .textColor
        label.backgroundColor = .textBackgroundColor
        label.drawsBackground = true
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        return label
    }
}

/// The adapter resolves and revalidates a destination. Both paths through the
/// native prompt use the same button order and keyboard-accessible preview.
@MainActor
class TerminalLinkPresenter: TerminalConsent {
    func confirmation(for url: URL?, displayPath: String? = nil) -> NSAlert {
        let alert = NSAlert()
        if let url {
            let file = url.isFileURL
            alert.messageText = file ? "Open this local file?" : "Open this web link?"
            alert.informativeText =
                file
                ? "Resolved using the shell’s current folder."
                : "Check the destination before opening."
            alert.accessoryView = destinationView(
                displayPath ?? (file ? url.path : url.absoluteString), file: file)
            alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
            alert.addButton(withTitle: file ? "Open File" : "Open Link").keyEquivalent = ""
        } else {
            alert.messageText = "Relative file unavailable"
            alert.informativeText =
                "Moon Rabbit couldn’t find an openable file in the local shell’s current folder."
            alert.addButton(withTitle: "OK")
        }
        return alert
    }

    private func destinationView(_ path: String, file: Bool) -> NSView {
        let limit = NSSize(width: 280, height: 192)
        let label = TerminalTextLabel.wrapping(path)
        label.lineBreakMode = .byCharWrapping
        label.preferredMaxLayoutWidth = limit.width
        label.setFrameSize(label.intrinsicContentSize)
        guard label.frame.height > limit.height else { return label }

        // Keep the buttons on screen even for paths expanded by escaping control characters.
        let scroll = NSTextView.scrollableTextView()
        scroll.setFrameSize(limit)
        guard let text = scroll.documentView as? NSTextView else { return label }
        text.isEditable = false
        text.isRichText = false
        text.font = label.font
        text.setAccessibilityLabel(file ? "File path" : "Link destination")
        text.delegate = self
        text.string = path
        return scroll
    }
}

extension TerminalLinkPresenter: NSTextViewDelegate {
    // The read-only destination otherwise consumes Return as a newline.
    func textView(_ textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(NSResponder.insertNewline(_:)),
            let button = textView.window?.defaultButtonCell
        else { return false }
        button.performClick(textView)
        return true
    }
}
