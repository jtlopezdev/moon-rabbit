// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The reader owns the draft. Closing it also retires the reference.
@MainActor
final class TerminalSelectionSharing: NSObject, NSTextFieldDelegate {
    typealias Style = SharedSelectionStyle
    let excerpt: SharedExcerpt
    weak var reader: TerminalReadingWindow?
    let choices = NSPopUpButton()
    let hint = NSTextField(
        wrappingLabelWithString:
            "The prompt includes your question and the full excerpt. In an agent pane, choose Edit → Insert Shared Selection."
    )
    let question = NSTextField()
    let reference = NSButton()
    let search = NSStackView()
    let disclosure = SharedPromptPreview()
    let privacy = Style.label("Only selected terminal text is included.")
    let stage = Style.label("Preview", weight: .medium)
    private let showSource: () -> Bool
    private let copyText: (String) -> Bool

    init(excerpt: SharedExcerpt, showSource: @escaping () -> Bool, copy: @escaping (String) -> Bool)
    {
        self.excerpt = excerpt
        self.showSource = showSource
        copyText = copy
        super.init()
        configureQuestion()
    }

    var prompt: String { excerpt.prompt(question: question.stringValue) }
    var menuLabel: String { excerpt.menuLabel(question: question.stringValue) }
    var label: String {
        let lines = excerpt.lineCount == 1 ? "1 line" : "\(excerpt.lineCount) lines"
        return "\(excerpt.id) · \(lines)"
    }

    private func configureQuestion() {
        question.placeholderString = "Ask about this selection…"
        question.cell?.setAccessibilityLabel("Question for agent")
        question.font = .systemFont(ofSize: 18, weight: .semibold)
        question.textColor = Style.ink
        question.isBezeled = false
        question.drawsBackground = false
        question.lineBreakMode = .byWordWrapping
        question.cell?.truncatesLastVisibleLine = true
        question.delegate = self
        question.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        question.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        question.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
    }

    @objc func chooseDraft() {
        reader?.sidebar?.select(choices.indexOfSelectedItem)
    }

    @objc func closeDraft() {
        reader?.close()
    }

    @objc func copyForAgent() {
        let copied = copyText(prompt)
        if copied { markAction("Copied") }
        reader?.reportSharingStatus(copied ? "Prompt copied" : "Copy failed. Check the clipboard.")
    }

    func markAction(_ title: String) {
        stage.stringValue = title
        stage.textColor = Style.success
    }

    @objc func reveal() {
        guard let reader, !showSource() else { return }
        if reader.isVisible && !reader.isKeyWindow { reader.makeKeyAndOrderFront(nil) }
        reader.reportSharingStatus("Original unavailable. Showing saved text.")
    }

    @objc func toggleFind() {
        guard let reader else { return }
        search.isHidden.toggle()
        if search.isHidden {
            reader.hostWindow.makeFirstResponder(reader.textView)
        } else {
            reader.searchField.selectText(nil)
        }
    }

    func controlTextDidBeginEditing(_ notification: Notification) {
        (question.currentEditor() as? NSTextView)?.enabledTextCheckingTypes = 0
    }

    func controlTextDidChange(_ notification: Notification) {
        stage.stringValue = "Preview"
        stage.textColor = Style.muted
        reader?.reportSharingStatus("")
        disclosure.update(question: question.stringValue)
    }

    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy command: Selector
    ) -> Bool {
        guard command == #selector(NSResponder.cancelOperation(_:)), let reader else {
            return false
        }
        if let sidebar = reader.sidebar {
            sidebar.returnToTerminal()
            return true
        }
        return reader.hostWindow.makeFirstResponder(reader.textView)
    }
}

extension TerminalSelectionSharing: NSTextViewDelegate {
    func configureReference(for text: NSTextView) {
        text.delegate = self
        reference.title = excerpt.id
        reference.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
        reference.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
        reference.imagePosition = .imageOnly
        reference.widthAnchor.constraint(equalToConstant: 22).isActive = true
        reference.contentTintColor = Style.accent
        reference.isBordered = false
        reference.target = self
        reference.action = #selector(copyReference)
        reference.setAccessibilityLabel("Copy Reference")
        reference.setAccessibilityValue(reference.title)
        reference.toolTip = "Copy reference (\(reference.title))"
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard let view = notification.object as? NSTextView else { return }
        reference.title = excerpt.citation(for: view.selectedRange())
        reference.imagePosition = .imageOnly
        reference.toolTip = "Copy reference (\(reference.title))"
        reference.setAccessibilityValue(reference.title)
    }

    @objc private func copyReference() {
        let copied = copyText(reference.title)
        reader?.reportSharingStatus(
            copied ? "Reference copied" : "Copy failed. Check the clipboard.")
    }
}

extension TerminalReadingWindow {
    func installSharing(_ sharing: TerminalSelectionSharing) {
        guard let scroll = textView.enclosingScrollView else { return }
        self.sharing = sharing
        sharing.reader = self
        sharing.disclosure.reader = self
        for view in [scroll, searchField, previousButton, nextButton, status] {
            view.removeFromSuperview()
        }
        contentMinSize = NSSize(width: 360, height: SharingWindowGeometry.minimumHeight)
        subtitle = sharing.label
        titlebarAppearsTransparent = true
        backgroundColor = SharedSelectionStyle.paper
        contentView = sharing.layout(in: self, scroll: scroll)
        setContentSize(NSSize(width: 410, height: 470))
        center()
        makeFirstResponder(textView)
    }

    func revealCitation(_ citation: String, range: NSRange) {
        sidebar?.show(self)
        let host = hostWindow
        if host.isMiniaturized { host.deminiaturize(nil) }
        host.revealTerminalTab()
        host.makeFirstResponder(textView)
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
        reportSharingStatus("Showing \(citation.trimmingCharacters(in: .whitespacesAndNewlines))")
    }
}
