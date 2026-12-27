// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The reader owns the draft. Closing it also retires the reference.
@MainActor
final class TerminalSelectionSharing: NSObject {
    typealias Style = SharedSelectionStyle
    let excerpt: SharedExcerpt
    weak var reader: TerminalReading?
    weak var insertionItem: NSMenuItem?
    let choices = NSPopUpButton()
    private(set) var lastQueued: SharedDraft?
    let question = NSTextField()
    let reference = NSButton()
    weak var composerView: NSView?
    let checkControls = NSStackView()
    weak var standaloneTools: NSView?
    let splitTools = Style.row([], height: DraftPaneLayout.bar)
    weak var wrapButton: NSButton?
    private var revealed: SharedCitation?
    let search = NSStackView()
    let disclosure = SharedPromptPreview()
    let actions = SharedDraftActions()
    let privacy = Style.label(
        "This draft uses your question and selected output.", color: .labelColor)
    let promptRule = Style.line()
    let bottomRule = Style.line()
    let actionRule: DraftRule
    var style: Style
    var toolbarIcons: [NSButton] = []
    weak var toolbarTitle: NSTextField?
    let sourceTitle: String
    private let showSource: () -> Bool
    private let copyText: (String) -> Bool

    init(
        excerpt: SharedExcerpt, theme: TerminalTheme = .moonRabbit,
        sourceTitle: String = "Show in Terminal",
        showSource: @escaping () -> Bool, copy: @escaping (String) -> Bool
    ) {
        self.excerpt = excerpt
        style = Style(theme)
        actionRule = DraftRule(style: style)
        self.sourceTitle = sourceTitle
        self.showSource = showSource
        copyText = copy
        super.init()
        let help =
            "Moon Rabbit adds instructions, a reference and line numbers. "
            + "The receiving CLI keeps its own history, tools and permissions."
        privacy.toolTip = help
        privacy.setAccessibilityHelp(help)
        configureQuestion()
    }

    private var revision: UInt64 = 0
    var snapshot: SharedDraft {
        SharedDraft(
            excerpt: excerpt, question: question.stringValue, revision: revision,
            run: reader?.sidebar?.recipient?.evidence?.nextRun)
    }
    var isComposing: Bool { (question.currentEditor() as? NSTextView)?.hasMarkedText() == true }
    var prompt: String { snapshot.prompt }
    func matches(_ draft: SharedDraft) -> Bool {
        !isComposing && draft.run == snapshot.run
            && draft.matches(question: question.stringValue, revision: revision)
    }

    func invalidateInsertion() {
        insertionItem?.representedObject = nil
        insertionItem?.title = "Review the draft again"
        insertionItem?.isEnabled = false
        insertionItem = nil
    }
    var menuLabel: String { excerpt.menuLabel(question: question.stringValue) }
    var label: String {
        excerpt.lineCount == 1 ? "1 selected line" : "\(excerpt.lineCount) selected lines"
    }

    private func configureQuestion() {
        question.cell?.setAccessibilityLabel("Question for agent")
        question.font = .systemFont(ofSize: 15, weight: .semibold)
        question.isBezeled = false
        question.drawsBackground = false
        question.lineBreakMode = .byWordWrapping
        question.cell?.truncatesLastVisibleLine = true
        question.delegate = self
        question.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        question.maximumNumberOfLines = 3
        let height = question.intrinsicContentSize.height * 3
        question.heightAnchor.constraint(greaterThanOrEqualToConstant: height).isActive = true
    }

    @objc func chooseDraft() {
        reader?.sidebar?.select(choices.indexOfSelectedItem)
    }

    @objc func closeDraft() {
        reader?.close()
    }

    @objc func copyForAgent() {
        guard let reader, !isComposing else { return }
        let copied = copyText(prompt)
        reader.reportSharingStatus(copied ? "Prompt copied" : "Copy failed. Check the clipboard.")
    }

    func recordQueued(_ draft: SharedDraft, message: String, visible: String? = nil) {
        guard let reader else { return }
        lastQueued = draft
        disclosure.refreshHistory()
        if matches(draft) { reader.reportSharingStatus(message, visible: visible) }
    }

    func retire() {
        reader?.sidebar?.recipient?.evidence?.forget(self)
        invalidateInsertion()
        lastQueued = nil
        reader = nil
        disclosure.retire()
    }

    @objc func reveal() {
        guard let reader, !showSource() else { return }
        if let window = reader.hostWindow as? TerminalReadingWindow, window.isVisible,
            !window.isKeyWindow
        {
            window.makeKeyAndOrderFront(nil)
        }
        reader.reportSharingStatus("Original unavailable. Showing saved text.")
    }

    @objc func toggleFind() {
        guard let reader else { return }
        if search.isHidden { reader.sidebar?.panel?.beginInspection() }
        search.isHidden.toggle()
        reader.sidebar?.panel?.resizeReview()
        if search.isHidden {
            reader.hostWindow?.makeFirstResponder(reader.textView)
        } else {
            reader.searchField.selectText(nil)
        }
    }

}

extension TerminalSelectionSharing: NSTextFieldDelegate {
    func controlTextDidBeginEditing(_ notification: Notification) {
        reader?.textView.returnFromCitation = nil
        (question.currentEditor() as? NSTextView)?.enabledTextCheckingTypes = 0
    }

    func controlTextDidChange(_ notification: Notification) {
        reader?.sidebar?.panel?.cancelReview()
        invalidateInsertion()
        revision &+= 1
        if !isComposing, choices.numberOfItems > 1 {
            choices.selectedItem?.title = menuLabel
        }
        updateSizeWarning(afterEdit: true)
        disclosure.questionChanged()
    }

    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy command: Selector
    ) -> Bool {
        guard let reader, !textView.hasMarkedText() else { return false }
        if command == #selector(NSResponder.insertNewline(_:)) {
            return actions.reviewFromQuestion()
        }
        if command == #selector(NSResponder.insertTab(_:)) { return moveFocus() }
        guard command == #selector(NSResponder.cancelOperation(_:)) else { return false }
        if let sidebar = reader.sidebar {
            sidebar.returnToTerminal()
            return true
        }
        return reader.hostWindow?.makeFirstResponder(reader.textView) == true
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
        reference.isBordered = false
        reference.target = self
        reference.action = #selector(copyReference)
        reference.setAccessibilityLabel("Copy Reference")
        reference.setAccessibilityValue(reference.title)
        reference.toolTip = "Copy reference (\(reference.title))"
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard let view = notification.object as? NSTextView else { return }
        guard revealed?.range != view.selectedRange() else { return }
        revealed = nil
        updateReference(excerpt.citation(for: view.selectedRange()))
    }

    func showReference(_ citation: SharedCitation) {
        revealed = citation
        updateReference(citation.token)
    }

    private func updateReference(_ token: String) {
        reference.title = token
        reference.imagePosition = .imageOnly
        reference.toolTip = "Copy reference (\(reference.title))"
        reference.setAccessibilityValue(reference.title)
    }

    @objc func copyReference() {
        guard let reader else { return }
        let copied = copyText(reference.title)
        reader.reportSharingStatus(
            copied ? "Reference copied" : "Copy failed. Check the clipboard.")
    }
}
