// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

import class SwiftTerm.LocalProcess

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
    var hasTextSelection: Bool { terminal.selectedRanges.contains { $0.rangeValue.length > 0 } }
    var supportsSemanticHistory: Bool { false }
    var optionAsMetaKey: Bool {
        get { terminal.optionAsMetaKey }
        set { terminal.optionAsMetaKey = newValue }
    }

    func foregroundActivity() -> TerminalForeground { process.foregroundSample().activity }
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

    func performHistoryAction(_ action: TerminalHistoryAction) {
        if action == .returnToLive { scroll(by: .min) }
    }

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
    func send(_ bytes: [UInt8], bracketed: Bool? = nil) -> Bool {
        send(.bytes(bytes), bracketed: bracketed)
    }

    func paste(_ text: String) { clipboard.paste(text) }
}

extension PrismSession {
    func deliver(_ effects: [PrismEffect], origin: PrismOutput.Origin) {
        for effect in effects {
            guard !isClosed else { return }
            deliver(effect, origin: origin)
        }
    }

    private func deliver(_ effect: PrismEffect, origin: PrismOutput.Origin) {
        switch effect {
        case .bell:
            sound()
            onEvent?(.bell)
        case .refused: NSSound.beep()
        case .title(let title): publish(title, origin: origin)
        case .report(let packet): report(packet, origin: origin)
        }
    }

    private func publish(_ title: String, origin: PrismOutput.Origin) {
        onEvent?(.titleChanged(title))
        if !isClosed { attention.receive(title: title, job: origin.job) }
    }

    private func report(_ packet: PrismReport, origin: PrismOutput.Origin) {
        switch packet {
        case .text(52, let text):
            clipboard.receive(text, origin: origin) { [weak self] bytes in self?.respond(bytes) }
        case .text(7501, let text): attention.receive(status: text, job: origin.job)
        case .text(133, _): attention.clearActive()
        case .text(let code, let text): notifications.receive(code: code, payload: Array(text.utf8))
        case .kittyNotification(let bytes): notifications.receive(code: 99, payload: bytes)
        }
    }

    private func respond(_ bytes: [UInt8]) {
        guard isRunning, process.shellPid > 0 else { return }
        if !writer.enqueue(bytes) { NSSound.beep() }
    }

    func connectView() {
        terminal.fileSession = self
        terminal.findDocument = { [weak self] in
            guard let self, !isClosed else { return nil }
            return PrismFindDocument(
                rows: machine.textRows(), first: machine.historyCount - machine.scrolledBack,
                height: machine.rows)
        }
        terminal.canCopy = { [weak self] in self?.isClosed == false }
        terminal.onResize = { [weak self] in self?.resize(columns: $0, rows: $1) }
        terminal.onScroll = { [weak self] in self?.scroll(by: $0) }
        terminal.onInput = { [weak self] in self?.send($0) }
        attention.changed = { [weak self] in self?.onEvent?(.programStatusesChanged) }
    }

    func disconnectView() {
        clipboard.deactivate()
        links.deactivate()
        terminal.filePromises.removeAll()
        targets.invalidate()
        terminal.onInput = nil
        terminal.onPaste = nil
        attention.stop()
    }
}
