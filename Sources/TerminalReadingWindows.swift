// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The application owns open drafts here, whether docked, hidden behind another
/// draft or detached. A window is just one possible host for a reading.
@MainActor
final class TerminalReadingWindows: NSObject, NSWindowDelegate {
    private(set) var drafts: [TerminalReading] = []
    private(set) var windows: [TerminalReadingWindow] = []

    func present(_ reader: TerminalReading, beside terminal: TerminalWindow?) {
        guard reader.owner == nil, reader.sharing?.reader === reader else { return }
        drafts.append(reader)
        reader.owner = self
        if let terminal { return terminal.dock(reader) }
        detach(reader, activate: true)
    }

    func present(_ window: TerminalReadingWindow) {
        show(window, activate: true)
    }

    func detach(_ reader: TerminalReading, activate: Bool) {
        guard reader.owner === self, reader.sidebar == nil,
            !windows.contains(where: { $0.reading === reader })
        else { return }
        show(TerminalReadingWindow(reader), activate: activate)
    }

    private func show(_ window: TerminalReadingWindow, activate: Bool) {
        windows.append(window)
        window.delegate = self
        if activate { window.makeKeyAndOrderFront(nil) } else { window.orderFront(nil) }
    }

    func close(_ reader: TerminalReading) {
        guard reader.owner === self else { return }
        // Remove the lookup before resigning an editor or invoking AppKit.
        reader.owner = nil
        drafts.removeAll { $0 === reader }
        reader.sharing?.invalidateInsertion()
        reader.sharing?.reader = nil
        reader.sharing?.disclosure.reader = nil
        reader.textView.reader = nil
        reader.sidebar?.remove(reader)
        windows.first { $0.reading === reader }?.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? TerminalReadingWindow else { return }
        windows.removeAll { $0 === window }
        close(window.reading)
    }

    func closeAll() {
        for draft in drafts { close(draft) }
        for window in windows { window.close() }
    }
}
