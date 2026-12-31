// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismSession {
    var canLaunch: Bool { machine.phase == .ready }
    var isClosed: Bool { machine.phase == .closed }
    var isRunning: Bool { machine.phase == .running && process.running }
    var hasScrollableHistory: Bool { machine.historyCount > 0 }
    var isScrolledBack: Bool { machine.scrolledBack > 0 }
    var alternate: Bool { machine.alternate }
    var attentionEpisodes: [TerminalTabIndicator: UInt64] { attention.episodes.current }
    func scrollbackExportData() -> Data { Data(machine.export().utf8) }

    var view: NSView { terminal }
    var backgroundColor: NSColor { terminal.backgroundColor }
    var minimumViewportSize: CGSize { terminal.minimumViewportSize }
    var hasTextSelection: Bool { terminal.hasSelection }
    var canUseSelectionForFind: Bool {
        guard hasTextSelection else { return false }
        // A physical separator at a soft wrap has no searchable text.
        // Avoid extracting an entire scrollback selection to validate a menu.
        if let span = terminal.historySelection {
            if span.last.offset > 0 || span.first.row == span.last.row { return true }
            return terminal.selectedPlainText?.isEmpty == false
        }
        return terminal.selectedRange().length > 1 || terminal.selectedPlainText?.isEmpty == false
    }
    var supportsSemanticHistory: Bool { !isClosed && machine.hasPrompt }
    var optionAsMetaKey: Bool {
        get { terminal.optionAsMetaKey }
        set { terminal.optionAsMetaKey = newValue }
    }

    var foregroundSample: TerminalProcessGroup { process.foregroundSample() }
    func foregroundActivity() -> TerminalForeground { foregroundSample.activity }
    func directorySample() -> ShellDirectorySample { process.directorySample() }

    func installAppearance(theme: TerminalTheme) { applyTheme(theme) }
    func applyTheme(_ theme: TerminalTheme) { terminal.applyTheme(theme) }
    func applyFont(_ font: NSFont) {
        terminal.applyFont(font.withSize(terminal.font?.pointSize ?? font.pointSize))
    }

    func zoomText(_ zoom: TerminalTextZoom) {
        let font = terminal.font ?? TerminalFontPreference.systemFont
        let size = zoom.size(after: Int(font.pointSize))
        terminal.applyFont(font.withSize(CGFloat(size)))
    }

    func find(_ sender: NSMenuItem) { terminal.performFindPanelAction(sender) }

    func prepareFileInsertion() -> TerminalFileInsertion? { preparePaste() }

    func preparePaste() -> (@MainActor (String) -> Void)? {
        guard isRunning, let target = targets.snapshot() else { return nil }
        return { [weak self] text in
            guard let self, targets.snapshot() === target, isActivePane?() != false else {
                return
            }
            paste(text)
        }
    }

    @discardableResult
    func send(input: PrismInput, bracketed: Bool? = nil, idleOnly: Bool = false) -> Bool {
        guard isRunning, process.shellPid > 0 else { return false }
        guard admit(input, bracketed: bracketed, idleOnly: idleOnly) else {
            NSSound.beep()
            return false
        }
        finishInput(input, acknowledge: true)
        return true
    }

    func finishInput(_ input: PrismInput?, acknowledge: Bool) {
        terminal.liveFind?.cancel()
        targets.invalidate()
        drainInput(key: input)
        if acknowledge { attention.acknowledge() }
        if isScrolledBack && !isClosed { render() }
    }

    // A file drop can preserve the target for another promised file. A wheel
    // report (no key) can bypass send. Both change the recipient's input.
    // Local scrolling and automatic terminal replies do neither.
    func drainInput(key: PrismInput?) {
        inputRevision &+= 1
        writer.drain()
        guard let observer = afterDraft else { return }
        afterDraft = nil
        if case .bytes([13])? = key { observer(true) } else { observer(false) }
    }

    @discardableResult
    func send(_ bytes: [UInt8], bracketed: Bool? = nil) -> Bool {
        send(input: .bytes(bytes), bracketed: bracketed)
    }

    func paste(_ text: String) { clipboard.paste(text) }
}

extension PrismSession {
    func deliver(_ record: PrismRecord) {
        switch record {
        case .title(let title, let job):
            onEvent?(.titleChanged(title))
            guard !isClosed else { return }
            attention.receive(title: title, job: job)
        case .status(let text, let job): attention.receive(status: text, job: job)
        case .clipboard(let text, let origin):
            clipboard.receive(text, origin: origin) { [weak self] bytes in self?.respond(bytes) }
        case .event(let event): deliver(event: event)
        }
    }

    private func deliver(event: PrismRecord.Event) {
        switch event {
        case .bell:
            sound()
            onEvent?(.bell)
        case .refused: NSSound.beep()
        case .attention(let boundary): attention.receive(boundary)
        case .notification(let code, let text):
            notifications.receive(code: code, payload: Array(text.utf8))
        case .kitty(let bytes): notifications.receive(code: 99, payload: bytes)
        }
    }

    private func respond(_ bytes: [UInt8]) {
        guard isRunning, process.shellPid > 0 else { return }
        if !writer.enqueue(bytes) { NSSound.beep() }
    }

    func connectView() {
        terminal.fileSession = self
        terminal.findSource = { [weak self] in self?.findSource() }
        terminal.canCopy = { [weak self] in self?.isClosed == false }
        terminal.onResize = { [weak self] in self?.resize(columns: $0, rows: $1) }
        terminal.onScroll = { [weak self] in self?.scroll(by: $0) }
        terminal.onWheel = { [weak self] in self?.wheel($0) }
        terminal.onInput = { [weak self] in self?.send(input: $0) }
        attention.changed = { [weak self] in self?.onEvent?(.programStatusesChanged) }
    }

    func disconnectView() {
        terminal.liveFind?.cancel()
        terminal.cancelSelectionDrag()
        clipboard.deactivate()
        links.deactivate()
        terminal.filePromises.removeAll()
        targets.invalidate()
        terminal.onInput = nil
        terminal.onPaste = nil
        if case .ended(.exited) = machine.phase {
            attention.stop(keepingResult: true)
        } else {
            attention.stop()
        }
    }
}
