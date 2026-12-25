// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalWindow {
    var workspaceFrame: NSRect { sharingSidebar?.geometry.withoutSidebar(frame) ?? frame }

    func dock(_ reader: TerminalReadingWindow) {
        if let sharingSidebar { return sharingSidebar.add(reader) }
        let geometry = SharingWindowGeometry(
            frame: frame, minimumSize: minSize,
            chromeHeight: frame.height - contentLayoutRect.height,
            available: styleMask.contains(.fullScreen) ? nil : screen?.visibleFrame)
        guard geometry.expanded.width >= geometry.minimum.width,
            geometry.expanded.height >= geometry.minimum.height, let contentView
        else { return reader.makeKeyAndOrderFront(nil) }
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
    let geometry: SharingWindowGeometry
    private let originalMinimum: NSSize
    private var readings: [TerminalReadingWindow] = []
    private(set) var current: TerminalReadingWindow?
    private let heading = NSView()

    init(geometry: SharingWindowGeometry, minimum: NSSize) {
        self.geometry = geometry
        originalMinimum = minimum
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    var focused: TerminalReadingWindow? {
        guard let responder = window?.firstResponder as? NSView else { return nil }
        return responder.isDescendant(of: self) ? current : nil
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
                Style.label("You", size: 13, color: Style.ink, weight: .semibold),
                Style.label("Terminal"), NSView(), Style.symbol("lock"),
                Style.label("Private shell"),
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

    func add(_ reader: TerminalReadingWindow) {
        guard let panel = reader.contentView else { return }
        reader.makeFirstResponder(nil)
        reader.initialFirstResponder = nil
        reader.contentView = nil
        reader.dockedView = panel
        reader.sidebar = self
        readings.append(reader)
        show(reader)
    }

    func show(_ reader: TerminalReadingWindow) {
        guard let view = reader.dockedView, let draft = reader.sharing,
            let index = readings.firstIndex(of: reader)
        else { return }
        if current !== reader {
            if focused != nil { returnToTerminal() }
            current?.dockedView?.removeFromSuperview()
            current = reader
            pin(view, to: self)
        }
        draft.choices.removeAllItems()
        draft.choices.addItems(withTitles: readings.compactMap { $0.sharing?.label })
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

    func remove(_ reader: TerminalReadingWindow) {
        guard let index = readings.firstIndex(of: reader) else { return }
        if current === reader, focused != nil { returnToTerminal() }
        readings.remove(at: index)
        reader.sidebar = nil
        reader.dockedView?.removeFromSuperview()
        reader.dockedView = nil
        if current === reader { current = nil }
        if let next = current ?? readings.last {
            show(next)
        } else {
            unmount()
        }
    }

    private func unmount() {
        guard let host = window as? TerminalWindow else { return }
        host.sharingSidebar = nil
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
    func detachAll() {
        // Closing the last live pane must not discard a saved question or citation.
        let host = window as? TerminalWindow
        if focused != nil { host?.makeFirstResponder(nil) }
        for reader in readings {
            reader.sharing?.choices.isHidden = true
            reader.sharing?.disclosure.prepareForDetachment()
            let panel = reader.dockedView
            panel?.removeFromSuperview()
            reader.dockedView = nil
            reader.sidebar = nil
            panel?.translatesAutoresizingMaskIntoConstraints = true
            reader.contentView = panel
            reader.makeFirstResponder(reader.textView)
            reader.orderFront(nil)
        }
        readings.removeAll()
        current = nil
        host?.sharingSidebar = nil
    }
}
