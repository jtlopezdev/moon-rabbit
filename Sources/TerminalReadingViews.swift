// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
final class KeptTextView: NSTextView {
    weak var reader: TerminalReading?
    var returnFromCitation: (() -> Bool)?

    override func drawBackground(in rect: NSRect) {
        guard let draft = reader?.sharing, let textLayoutManager else {
            return super.drawBackground(in: rect)
        }
        // Highlight the printed lines even when a short excerpt leaves space below.
        let height =
            textLayoutManager.usageBoundsForTextContainer.height + 2 * textContainerInset.height
        let block = NSRect(x: 0, y: 0, width: bounds.width, height: height)
        draft.style.highlight.setFill()
        NSBezierPath(roundedRect: block, xRadius: 6, yRadius: 6).fill()
    }

    override func keyDown(with event: NSEvent) {
        if reader?.visit != nil, handleCheckKey(event, from: self) { return }
        if event.charactersIgnoringModifiers == "\t",
            event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]),
            reader?.sharing?.moveFocus() == true
        {
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if let visit = reader?.visit { return visit.done() }
        let restore = returnFromCitation
        returnFromCitation = nil
        reader?.sidebar?.panel?.finishCheck()
        if restore?() == true { return }
        guard let sidebar = reader?.sidebar else { return super.cancelOperation(sender) }
        sidebar.returnToTerminal()
    }

    override func copy(_ sender: Any?) {
        reader?.copySelection()
    }

    override func performFindPanelAction(_ sender: Any?) {
        guard let item = sender as? NSMenuItem else { return }
        reader?.find(item)
    }
}

extension TerminalReading {
    func labelDocument(_ title: String) {
        // Keep literal file names intact. Use sentence case for app labels.
        if let source = visit?.displayed?.source, source.command == nil {
            textView.setAccessibilityLabel(title)
        } else {
            textView.setAccessibilityLabel(String(title.prefix(1)) + title.dropFirst().lowercased())
        }
    }

    // Keep the invoking pane while inspecting another part of this same
    // reading, including a prompt selected in a detached window.
    func trackCitationFocus(_ responder: NSResponder?) {
        guard textView.returnFromCitation != nil else { return }
        if let focused = responder as? NSView, focused.isDescendant(of: view) { return }
        textView.returnFromCitation = nil
    }
}

final class SharedPromptText: NSTextView {
    weak var excerpt: KeptTextView?

    override func cancelOperation(_ sender: Any?) {
        guard let excerpt else { return super.cancelOperation(sender) }
        excerpt.cancelOperation(sender)
    }
}

extension TerminalReading {
    func keptLayout(_ scroll: NSScrollView) -> NSView {
        let view = NSView()
        let strip = NSStackView(views: [searchField, previousButton, nextButton])
        let options = makeReadingOptions()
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
}

extension NSTextView {
    // The question preview and retained output both wrap plain text.
    // Their literal contents must never reach AppKit's text checker or Find panel.
    func configureReading(fontSize: CGFloat, inset: NSSize) {
        isRichText = false
        isEditable = false
        isSelectable = true
        enabledTextCheckingTypes = 0
        usesFindPanel = false
        font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textContainerInset = inset
        autoresizingMask = .width
        isVerticallyResizable = true
        textContainer?.widthTracksTextView = true
    }
}
