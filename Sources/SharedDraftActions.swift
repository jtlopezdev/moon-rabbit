// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalSelectionSharing {
    func configureDestination(_ recipient: TerminalDraftRecipient?) {
        disclosure.refreshDestination()
        actions.configure(for: recipient)
        let help = recipient == nil ? "Copy with ⌘Return" : "Review with Return. Copy with ⌘Return."
        question.cell?.setAccessibilityHelp(help)
        question.toolTip = help
        updateSizeWarning()
    }

    func updateSizeWarning(afterEdit: Bool = false) {
        let issue = snapshot.sizeIssue
        actions.update(issue: issue, inspecting: disclosure.showingQueued)
        if let issue {
            reader?.reportSharingStatus(issue.message)
        } else if afterEdit
            || reader?.status.stringValue == DraftInsertionIssue.overCheckLimit.message
        {
            reader?.reportSharingStatus("")
        }
    }
}

@MainActor
final class SharedDraftActions: NSObject {
    typealias Style = SharedSelectionStyle
    private let row = NSStackView()
    private let copy = SharingButton()
    private weak var draft: TerminalSelectionSharing?
    private weak var destination: TerminalDraftRecipient?
    private weak var review: SharingButton?
    private weak var primarySurface: NSBox?

    func update(issue: DraftInsertionIssue?, inspecting: Bool) {
        let title = inspecting ? "Copy Current" : "Copy for Agent"
        let enabled = issue == nil && !inspecting
        if copy.title != title || (review?.isEnabled ?? enabled) != enabled {
            copy.title = title
            review?.isEnabled = enabled
            refreshColors()
        }
        let hint =
            inspecting
            ? "Show the current prompt first" : "Review without pasting (Return in the question)"
        review?.toolTip = issue?.message ?? hint
    }

    func refreshColors() {
        guard let style = draft?.style else { return }
        copy.attributedTitle = titleForButton(
            copy, color: review == nil ? style.buttonText : style.ink)
        primarySurface?.fillColor = style.review
        guard let review else { return }
        let cancelling = review.action == #selector(TerminalDraftPanel.cancelReview)
        review.contentTintColor = style.buttonText
        review.attributedTitle = titleForButton(
            review, color: cancelling ? style.review : style.buttonText)
        if cancelling {
            primarySurface?.fillColor = style.paper
        } else if !review.isEnabled {
            primarySurface?.fillColor = style.muted
        }
    }

    func makeRow(_ draft: TerminalSelectionSharing) -> NSStackView {
        self.draft = draft
        copy.title = "Copy for Agent"
        copy.target = draft
        copy.action = #selector(TerminalSelectionSharing.copyForAgent)
        copy.keyEquivalent = "\r"
        copy.keyEquivalentModifierMask = .command
        copy.toolTip = "Copy the question and numbered lines (⌘Return)"
        configure(for: nil)
        return row
    }

    func configure(for recipient: TerminalDraftRecipient?) {
        for view in row.arrangedSubviews { view.removeFromSuperview() }
        copy.removeFromSuperview()
        review = nil
        destination = recipient
        if let recipient {
            let title = "Review Draft"
            let button = SharingButton(title: title, target: self, action: #selector(reviewDraft))
            button.setAccessibilityLabel("Review Draft in \(recipient.position.capitalized)")
            button.image = returnKey()
            button.imagePosition = .imageTrailing
            review = button
            row.addArrangedSubview(primary(button, width: 136))
            row.addArrangedSubview(copy)
        } else {
            row.addArrangedSubview(primary(copy, width: 146))
        }
        row.addArrangedSubview(NSView())
        refreshColors()
    }

    private func returnKey() -> NSImage {
        let key = NSImage(size: NSSize(width: 28, height: 16), flipped: false) { _ in
            let symbol = NSImage(systemSymbolName: "return", accessibilityDescription: nil)
            symbol?.draw(in: NSRect(x: 1, y: 1, width: 15, height: 14))
            return true
        }
        key.isTemplate = true
        return key
    }

    func reviewing(in panel: TerminalDraftPanel) {
        // Keep Copy and Insert away from where the user just clicked.
        guard let review else { return }
        review.image = nil
        review.title = "Cancel Review"
        review.setAccessibilityLabel(review.title)
        review.target = panel
        review.action = #selector(TerminalDraftPanel.cancelReview)
        refreshColors()
        review.toolTip = "Keep editing without inserting this draft"
    }

    private func titleForButton(_ button: NSButton, color: NSColor) -> NSAttributedString {
        NSAttributedString(
            string: button.title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: color,
            ])
    }

    private func primary(_ button: SharingButton, width: CGFloat) -> NSBox {
        button.isBordered = false
        let surface = Style.surface(.clear, containing: button, radius: 5)
        primarySurface = surface
        surface.widthAnchor.constraint(equalToConstant: width).isActive = true
        surface.heightAnchor.constraint(equalToConstant: 34).isActive = true
        return surface
    }

    @objc private func reviewDraft(_ sender: NSButton) {
        guard sender === review else { return }
        startReview(keyboard: sender.window?.firstResponder === sender)
    }

    var buttons: [NSButton] { [review, copy].compactMap { $0 } }

    func reviewFromQuestion() -> Bool {
        guard destination != nil else { return false }
        startReview(keyboard: true)
        return true
    }

    private func startReview(keyboard: Bool) {
        guard review?.isEnabled == true, let destination, let sidebar = draft?.reader?.sidebar,
            sidebar.recipient === destination, sidebar.current?.sharing === draft
        else { return }
        sidebar.panel?.review(in: destination, keyboard: keyboard)
    }
}
