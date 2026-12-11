// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
final class TerminalPaneQuestionPreview: NSStackView {
    private let scroll = NSTextView.scrollableTextView()
    private var text: NSTextView? { scroll.documentView as? NSTextView }

    init(target: AnyObject, closeAction: Selector) {
        super.init(frame: .zero)
        text?.font = .systemFont(ofSize: NSFont.systemFontSize)
        text?.isEditable = false
        text?.setAccessibilityLabel("Full question")
        let close = NSButton(title: "Close Question", target: target, action: closeAction)
        close.keyEquivalent = "\u{1b}"
        orientation = .vertical
        alignment = .trailing
        spacing = 8
        addArrangedSubview(scroll)
        addArrangedSubview(close)
        scroll.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    func show(_ question: String) {
        text?.string = question
        text?.setSelectedRange(NSRange(location: 0, length: 0))
        text?.scroll(.zero)
        isHidden = false
        window?.makeFirstResponder(text)
    }

    func hide() {
        guard !isHidden else { return }
        isHidden = true
        text?.string = ""
    }
}
