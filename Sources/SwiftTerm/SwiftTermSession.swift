// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm

@MainActor
final class SwiftTermSession: TerminalSession {
    private enum Lifetime {
        case unlaunched, launched, closed
    }

    let terminal: SystemAppearanceTerminalView
    private let parentEnvironment: [String: String]
    private let clipboard: TerminalClipboard
    private let links: TerminalLinks
    private let programAttention: TerminalProgramAttention
    private var lifetime = Lifetime.unlaunched
    private var loginShell: TerminalLoginShell?
    private var notificationObservation: TerminalOscObservation?
    var onEvent: ((TerminalSessionEvent) -> Void)?
    var onNotification: ((TerminalNotificationMessage) -> Void)?

    var view: NSView { terminal }
    var minimumViewportSize: CGSize {
        let grid = terminal.terminalDimensions
        let optimal = terminal.getOptimalFrameSize().size
        // SwiftTerm reserves layout width for the regular legacy scroller.
        let scroller =
            terminal.scrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        let columnWidth = (optimal.width - scroller) / CGFloat(grid.cols)
        let rowHeight = optimal.height / CGFloat(grid.rows)
        return CGSize(width: ceil(scroller + 2 * columnWidth), height: ceil(rowHeight))
    }
    var backgroundColor: NSColor { terminal.effectiveBackgroundColor }
    var isRunning: Bool { terminal.process.running }
    var canLaunch: Bool { lifetime == .unlaunched }
    var isClosed: Bool { lifetime == .closed }
    var hasScrollableHistory: Bool { terminal.canScroll }
    var hasTextSelection: Bool { terminal.getSelection()?.isEmpty == false }
    var optionAsMetaKey: Bool {
        get { terminal.optionAsMetaKey }
        set { terminal.optionAsMetaKey = newValue }
    }
    var isActivePane: (@MainActor () -> Bool)? {
        get { clipboard.isActivePane }
        set { clipboard.isActivePane = newValue }
    }
    var programStatuses: [ProgramStatus] { isClosed ? [] : programAttention.programStatuses }
    var attentionEpisodes: [TerminalTabIndicator: UInt64] {
        isClosed ? [:] : programAttention.attentionEpisodes
    }

    init(
        frame: NSRect, parentEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        clipboardPasteboard: NSPasteboard = .general,
        isClipboardTarget: @escaping @MainActor (NSWindow) -> Bool = { $0.isKeyWindow },
        openRelativeFile: @escaping @MainActor (TerminalLinkRequest, URL) -> Void = {
            $0.openConfirmedFile($1)
        }
    ) {
        let options = TerminalOptions(
            termName: ShellEnvironment.terminalName, scrollback: 20_000,
            ansi256PaletteStrategy: .xterm)
        self.parentEnvironment = parentEnvironment
        terminal = SystemAppearanceTerminalView(
            frame: frame, font: TerminalFontPreference.systemFont,
            options: options)
        terminal.minimumContrastRatio = 4.6  // Allow 8-bit rounding at 4.5:1.
        terminal.registerFileDrops()
        terminal.optionAsMetaSide = .left
        terminal.optionAsMetaKeyForFunctionalKeys = true
        terminal.findBarProvider = TerminalFindControls.provider(for: terminal)
        clipboard = TerminalClipboard(
            terminal: terminal, pasteboard: clipboardPasteboard, isTargetWindow: isClipboardTarget)
        links = TerminalLinks(terminal: terminal, open: openRelativeFile)
        terminal.links = links
        programAttention = TerminalProgramAttention(
            terminal: terminal, foregroundJob: terminal.process.makeForegroundJobReader())
        terminal.setHostEventReceiver(
            TerminalSessionHostEvents(
                targets: terminal.inputTargets, attention: programAttention.receiver))
        terminal.processDelegate = self
        terminal.requiresReportedDirectoryForRelativeFileLinks = true
        terminal.onLinkRequest = { [weak self] request in self?.handleFileLink(request) ?? true }
    }

    private func handleFileLink(_ request: TerminalLinkRequest) -> Bool {
        links.handle(request) { [weak self] in
            guard let self, self.foregroundActivity() == .shell else { return nil }
            return self.directorySample().current
        }
    }

    func installAppearance(theme: TerminalTheme) {
        terminal.followSystemScrollerStyle()
        // SwiftTerm keeps Core Graphics active if Metal initialization fails.
        try? terminal.setUseMetal(true)
        applyTheme(theme)
        terminal.setEffectiveBackgroundChangeHandler { [weak self] in
            self?.terminal.refreshSelectionColors()
            self?.onEvent?(.backgroundChanged)
        }
    }

    func applyTheme(_ theme: TerminalTheme) {
        terminal.applyTheme(theme)
    }

    func applyFont(_ font: NSFont) {
        let resized = font.withSize(terminal.font.pointSize)
        if terminal.font != resized { terminal.font = resized }
    }

    func launch(_ plan: ShellLaunchPlan) {
        guard canLaunch else { return }
        lifetime = .launched
        if plan.arguments.isEmpty {
            let login = TerminalLoginShell(executable: plan.executable)
            loginShell = login
            let read = terminal.process.makeForegroundJobReader()
            terminal.setProcessOutputHandler { [weak login] in login?.observeOutput(readJob: read) }
        }
        observeNotifications()
        let environment = ShellEnvironment.entries(
            inheriting: parentEnvironment, overriding: plan.environment)
        terminal.startProcess(
            executable: plan.executable, args: plan.arguments, environment: environment,
            execName: plan.argumentZero, currentDirectory: plan.directory,
            fallbackDirectory: plan.fallbackDirectory)
    }

    private func observeNotifications() {
        let reports = TerminalNotificationReports { [weak self] message in
            guard let self, !isClosed else { return }
            onNotification?(message)
        }
        notificationObservation = terminal.observeOscEvents(
            codes: TerminalNotificationReports.codes,
            payloadPrefixLimit: TerminalNotificationReports.payloadPrefixLimit
        ) { event in
            reports.receive(code: event.code, payload: event.payload)
        }
    }

    @discardableResult
    func close() -> TerminalChildReaped? {
        guard !isClosed else { return nil }
        lifetime = .closed
        loginShell = nil
        notificationObservation = nil
        terminal.stopFollowingSystemScrollerStyle()
        terminal.setEffectiveBackgroundChangeHandler(nil)
        clipboard.deactivate()
        links.deactivate()
        programAttention.stop()
        terminal.setHostEventReceiver(DiscardingTerminalHostEvents())
        let child = terminal.process.terminateWithEscalation()
        terminal.discardPromisedFiles()
        terminal.updateUiClosed()
        return child.map { child in { @Sendable in child.isComplete } }
    }

    func foregroundActivity() -> TerminalForeground { terminal.process.foregroundSample().activity }

    func closeActivity() -> TerminalCloseActivity {
        terminal.process.closeActivity(login: loginShell)
    }

    func directorySample() -> ShellDirectorySample { terminal.process.directorySample() }
}

extension SwiftTermSession {
    func find(_ sender: NSMenuItem) {
        terminal.performFindPanelAction(sender)
    }

    func clearScrollback() { terminal.clearScrollback() }
    func prepareFileInsertion() -> TerminalFileInsertion? { terminal.prepareFileInsertion() }

    func scrollbackExportData() -> Data { terminal.scrollbackExportData() }

    func zoomText(_ zoom: TerminalTextZoom) {
        let current = Int(terminal.font.pointSize)
        let size = zoom.size(after: current)
        guard size != current else { return }
        terminal.font = terminal.font.withSize(CGFloat(size))
    }

    func performHistoryAction(_ action: TerminalHistoryAction) {
        switch action {
        case .previousPrompt, .nextPrompt:
            terminal.scrollToSemanticPrompt(searchingUpward: action == .previousPrompt)
        case .lastFailedCommand:
            terminal.scrollToLastSemanticCommand(matching: TerminalHistory.isFailure)
        case .selectLastCommandOutput:
            terminal.selectSemanticCommandOutput()
        }
    }
}

extension SwiftTermSession: LocalProcessTerminalViewDelegate {
    func bellRang(source: LocalProcessTerminalView, style: BellStyle) {
        guard !isClosed else { return }
        if style.playsSound { source.playDefaultBell() }
        onEvent?(.bell)
    }

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        // A child can exit without turning off mouse tracking. Keep its output selectable.
        if !isClosed { terminal.allowMouseReporting = false }
        finishProcess(.exited(exitCode))
    }

    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        guard !isClosed else { return }
        finishProcess(.launchFailed)
    }

    private func finishProcess(_ event: TerminalSessionEvent) {
        loginShell = nil
        terminal.discardPromisedFiles()
        clipboard.deactivate()
        links.shellExited()
        programAttention.stop()
        onEvent?(event)
    }

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        guard !isClosed else { return }
        onEvent?(.titleChanged(title))
    }

    func programStatusChanged(source: TerminalView, records: [TerminalProgramStatus]) {
        guard !isClosed else { return }
        if isRunning { programAttention.watch() }
        onEvent?(.programStatusesChanged)
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {
        // SwiftTerm has already updated the PTY.
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        guard !isClosed else { return }
        // A report is a hint to sample the local shell.
        onEvent?(.directoryReported)
    }
}
