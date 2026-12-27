// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// A native window exists only for a standalone reading or a detached draft.
@MainActor
final class TerminalReadingWindow: NSWindow {
    let reading: TerminalReading
    let origin: TerminalKeptOrigin?

    @discardableResult
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        guard super.makeFirstResponder(responder) else { return false }
        reading.trackCitationFocus(firstResponder)
        return true
    }

    init(_ reading: TerminalReading, origin: TerminalKeptOrigin? = nil) {
        self.reading = reading
        self.origin = origin
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 740, height: 440),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false)
        title = reading.title
        isReleasedWhenClosed = false
        isRestorable = false
        tabbingMode = .disallowed
        contentMinSize = NSSize(width: 340, height: 200)
        if let draft = reading.sharing { configure(for: draft) }
        reading.view.translatesAutoresizingMaskIntoConstraints = true
        contentView = reading.view
        initialFirstResponder = reading.textView
        makeFirstResponder(reading.textView)
        center()
    }

    private func configure(for draft: TerminalSelectionSharing) {
        draft.choices.isHidden = true
        titlebarAppearsTransparent = true
        backgroundColor = SharedSelectionStyle.paper
        let extra = draft.disclosure.extraHeight
        contentMinSize = NSSize(width: 360, height: SharingWindowGeometry.minimumHeight + extra)
        setContentSize(NSSize(width: 410, height: 470 + extra))
    }

    convenience init(
        text: String, log: TerminalRuntimeLog, pasteboard: NSPasteboard = .general,
        title: String = "Kept Visible Text", origin: TerminalKeptOrigin? = nil
    ) {
        self.init(
            TerminalReading(.kept(text, title: title), log: log, pasteboard: pasteboard),
            origin: origin)
    }
}
