// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalWindow {
    var workspaceFrame: NSRect { sharingSidebar?.geometry?.withoutSidebar(frame) ?? frame }

    func dock(_ reader: TerminalReading) {
        if let sharingSidebar { return sharingSidebar.add(reader) }
        let pairing = (windowController as? TerminalWindowController)?.draftPairing
        pairing?.refresh()
        if let pane = pairing?.recipient?.pane,
            let chrome = pane.view.superview as? TerminalPaneChrome
        {
            let sidebar = TerminalSharingSidebar(geometry: nil, minimum: minSize)
            sharingSidebar = sidebar
            chrome.mountDrafts(sidebar)
            sidebar.add(reader)
            return
        }
        dockBesideTerminal(reader)
    }

    private func dockBesideTerminal(_ reader: TerminalReading) {
        let geometry = SharingWindowGeometry(
            frame: frame, minimumSize: minSize,
            chromeHeight: frame.height - contentLayoutRect.height,
            available: styleMask.contains(.fullScreen) ? nil : screen?.visibleFrame)
        guard geometry.expanded.width >= geometry.minimum.width,
            geometry.expanded.height >= geometry.minimum.height, let contentView
        else {
            reader.owner?.detach(reader, activate: true)
            return
        }
        let sidebar = TerminalSharingSidebar(geometry: geometry, minimum: minSize)
        sharingSidebar = sidebar
        sidebar.mount(in: contentView)
        // Apply both offsets before AppKit lays out the next frame. The live
        // grid stays put when the screen can accommodate the entire sidebar.
        insetForSharing(width: SharingWindowGeometry.width, height: SharingWindowGeometry.header)
        setFrame(geometry.expanded, display: false)
        minSize = geometry.minimum
        sidebar.add(reader)
    }
}

/// One inspector per native tab. Its readings share no session, input path or
/// scrollback with the terminal split beside it.
@MainActor
final class TerminalSharingSidebar: NSView {
    typealias Style = SharedSelectionStyle
    let geometry: SharingWindowGeometry?
    weak var panel: TerminalDraftPanel?
    private let originalMinimum: NSSize
    private var readings: [TerminalReading] = []
    private(set) var current: TerminalReading?
    private let heading = NSView()

    init(geometry: SharingWindowGeometry?, minimum: NSSize) {
        self.geometry = geometry
        originalMinimum = minimum
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    var pairing: TerminalDraftPairing? {
        (window?.windowController as? TerminalWindowController)?.draftPairing
    }

    var recipient: TerminalDraftRecipient? { pairing?.recipient }

    func destinationChanged(_ message: String) {
        for reading in readings { reading.sharing?.invalidateInsertion() }
        if let recipient, recipient.pane?.view.superview !== panel?.superview {
            return remount(message: message)
        }
        panel?.updateDestination()
        current?.reportSharingStatus(message)
    }

    var focused: TerminalReading? {
        guard let responder = window?.firstResponder as? NSView else { return nil }
        return responder.isDescendant(of: panel ?? self) ? current : nil
    }

    func mount(in content: NSView) {
        let area = content.safeAreaLayoutGuide
        for view in [self, heading] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        let row = Style.row(
            [
                Style.symbol("terminal", color: Style.ink),
                Style.label("Live terminal", size: 13, color: Style.ink, weight: .semibold),
                NSView(),
            ], height: SharingWindowGeometry.header)
        pin(Style.surface(Style.paper, containing: row), to: heading)
        NSLayoutConstraint.activate([
            heading.leftAnchor.constraint(equalTo: area.leftAnchor),
            heading.topAnchor.constraint(equalTo: area.topAnchor),
            heading.rightAnchor.constraint(equalTo: leftAnchor),
            topAnchor.constraint(equalTo: area.topAnchor),
            bottomAnchor.constraint(equalTo: area.bottomAnchor),
            rightAnchor.constraint(equalTo: area.rightAnchor),
            widthAnchor.constraint(equalToConstant: SharingWindowGeometry.width),
        ])
    }

    private func pin(_ view: NSView, to parent: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: parent.topAnchor),
            view.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
            view.leftAnchor.constraint(equalTo: parent.leftAnchor),
            view.rightAnchor.constraint(equalTo: parent.rightAnchor),
        ])
    }

    func add(_ reader: TerminalReading) {
        guard reader.sidebar == nil else { return }
        reader.sidebar = self
        readings.append(reader)
        show(reader)
    }

    func show(_ reader: TerminalReading, expanding: Bool = true) {
        guard let draft = reader.sharing,
            let index = readings.firstIndex(of: reader)
        else { return }
        if current !== reader {
            if focused != nil { returnToTerminal() }
            current?.sharing?.choices.removeAllItems()
            current?.view.removeFromSuperview()
            current = reader
            pin(reader.view, to: self)
        }
        if expanding { panel?.expand() }
        draft.choices.removeAllItems()
        draft.choices.addItems(withTitles: readings.compactMap { $0.sharing?.menuLabel })
        draft.choices.selectItem(at: index)
        draft.choices.isHidden = readings.count < 2
        window?.contentView?.layoutSubtreeIfNeeded()
    }

    func select(_ index: Int) {
        guard readings.indices.contains(index) else { return }
        show(readings[index])
        current?.sharing?.question.selectText(nil)
    }

    func returnToTerminal() {
        guard let controller = window?.windowController as? TerminalWindowController else { return }
        window?.makeFirstResponder(controller.terminalView)
    }

    func remove(_ reader: TerminalReading) {
        guard let index = readings.firstIndex(of: reader) else { return }
        if current === reader, focused != nil { returnToTerminal() }
        readings.remove(at: index)
        reader.sharing?.choices.removeAllItems()
        reader.sidebar = nil
        reader.view.removeFromSuperview()
        if current === reader { current = nil }
        if let next = current ?? readings.last {
            show(next, expanding: current == nil)
        } else {
            unmount()
        }
    }

    private func unmount() {
        guard let host = window as? TerminalWindow else { return }
        host.sharingSidebar = nil
        if let chrome = panel?.superview as? TerminalPaneChrome {
            chrome.removeDrafts()
            return
        }
        guard let geometry else { return }
        host.minSize = originalMinimum
        heading.removeFromSuperview()
        removeFromSuperview()
        host.insetForSharing(width: 0, height: 0)
        if !host.styleMask.contains(.fullScreen) {
            host.setFrame(geometry.withoutSidebar(host.frame), display: false)
        }
        host.contentView?.layoutSubtreeIfNeeded()
    }

}

extension TerminalSharingSidebar {
    private func releaseReadings() -> [TerminalReading] {
        let detached = readings
        readings.removeAll()
        current = nil
        for reader in detached {
            reader.sharing?.choices.removeAllItems()
            reader.sharing?.disclosure.usePaneLayout(false)
            reader.sharing?.configureDestination(nil)
            reader.sharing?.invalidateInsertion()
            reader.view.removeFromSuperview()
            reader.sidebar = nil
        }
        return detached
    }

    func remount(message: String) {
        guard let host = window as? TerminalWindow else { return }
        let selected = current
        if focused != nil { returnToTerminal() }
        let detached = releaseReadings()
        unmount()
        for reader in detached { host.dock(reader) }
        if let selected {
            selected.sidebar?.show(selected)
            selected.reportSharingStatus(message)
        }
    }

    func detachAll() {
        // Closing the last live pane must not discard a saved question or citation.
        let host = window as? TerminalWindow
        if focused != nil { host?.makeFirstResponder(nil) }
        let detached = releaseReadings()
        host?.sharingSidebar = nil
        (panel?.superview as? TerminalPaneChrome)?.removeDrafts()
        for reader in detached { reader.owner?.detach(reader, activate: false) }
    }
}
