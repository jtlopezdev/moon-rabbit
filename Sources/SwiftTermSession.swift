// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm

enum TerminalSessionEvent {
    case exited(Int32?)
    case launchFailed
    case titleChanged(String)
    case directoryReported
    case programStatusesChanged
    case backgroundChanged
    case bell
}

@MainActor
protocol TerminalSession: AnyObject {
    var view: NSView { get }
    var backgroundColor: NSColor { get }
    var isRunning: Bool { get }
    var canLaunch: Bool { get }
    var isClosed: Bool { get }
    var attentionEpisodes: [TerminalTabIndicator: UInt64] { get }
    // Publish programStatusesChanged after updating attentionEpisodes.
    var onEvent: ((TerminalSessionEvent) -> Void)? { get set }
    var onNotification: ((TerminalNotificationMessage) -> Void)? { get set }

    func installAppearance(theme: TerminalTheme)
    func applyTheme(_ theme: TerminalTheme)
    func applyFont(_ font: NSFont)
    func find(_ sender: NSMenuItem)
    func zoomText(_ zoom: TerminalTextZoom)
    func performHistoryAction(_ action: TerminalHistoryAction)
    func launch(_ plan: ShellLaunchPlan)
    // Each pane launches once. Natural exit leaves its contents available until close.
    @discardableResult func close() -> TerminalChildReaped?
    func shellDirectory() -> String?
    func foregroundActivity() -> TerminalForeground
}

@MainActor
final class SwiftTermSession: TerminalSession {
    private enum Lifetime {
        case unlaunched, launched, closed
    }

    private let terminal: SystemAppearanceTerminalView
    private let parentEnvironment: [String: String]
    private let clipboard: TerminalClipboard
    private let links: TerminalLinks
    private let programAttention: TerminalProgramAttention
    private var lifetime = Lifetime.unlaunched
    private var notificationObservation: TerminalOscObservation?
    var onEvent: ((TerminalSessionEvent) -> Void)?
    var onNotification: ((TerminalNotificationMessage) -> Void)?

    var view: NSView { terminal }
    var backgroundColor: NSColor { terminal.effectiveBackgroundColor }
    var isRunning: Bool { terminal.process.running }
    var canLaunch: Bool { lifetime == .unlaunched }
    var isClosed: Bool { lifetime == .closed }
    var programStatuses: [ProgramStatus] { isClosed ? [] : programAttention.programStatuses }
    var attentionEpisodes: [TerminalTabIndicator: UInt64] { programAttention.attentionEpisodes }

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
        terminal.findBarProvider = { TerminalFindControls() }
        clipboard = TerminalClipboard(
            terminal: terminal, pasteboard: clipboardPasteboard, isTargetWindow: isClipboardTarget)
        links = TerminalLinks(terminal: terminal, open: openRelativeFile)
        terminal.links = links
        programAttention = TerminalProgramAttention(
            terminal: terminal, foregroundJob: terminal.process.makeForegroundJobReader())
        terminal.processDelegate = self
        terminal.requiresReportedDirectoryForRelativeFileLinks = true
        terminal.onLinkRequest = { [weak self] request in
            self?.handleFileLink(request) ?? true
        }
    }

    private func handleFileLink(_ request: TerminalLinkRequest) -> Bool {
        links.handle(request) { [weak self] in
            guard let self, self.foregroundActivity() == .shell else { return nil }
            return self.shellDirectory()
        }
    }

    func installAppearance(theme: TerminalTheme) {
        terminal.followSystemScrollerStyle()
        // SwiftTerm keeps Core Graphics active if Metal initialization fails.
        try? terminal.setUseMetal(true)
        applyTheme(theme)
        terminal.setEffectiveBackgroundChangeHandler { [weak self] in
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

    func find(_ sender: NSMenuItem) {
        terminal.performFindPanelAction(sender)
    }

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

    func launch(_ plan: ShellLaunchPlan) {
        guard canLaunch else { return }
        lifetime = .launched
        observeNotifications()
        let environment = ShellEnvironment.entries(
            inheriting: parentEnvironment, overriding: plan.environment)
        terminal.startProcess(
            executable: plan.executable, args: plan.arguments, environment: environment,
            execName: plan.argumentZero, currentDirectory: plan.directory)
    }

    private func observeNotifications() {
        let reports = TerminalNotificationReports()
        notificationObservation = terminal.observeOscEvents(
            codes: TerminalNotificationReports.codes,
            payloadPrefixLimit: TerminalNotificationReports.payloadPrefixLimit
        ) { [weak self] event in
            guard let message = reports.receive(event) else { return }
            // SwiftTerm delivers copied events in order on its observer queue.
            DispatchQueue.main.async { [weak self] in
                guard let self, !isClosed else { return }
                onNotification?(message)
            }
        }
    }

    @discardableResult
    func close() -> TerminalChildReaped? {
        guard !isClosed else { return nil }
        lifetime = .closed
        notificationObservation = nil
        terminal.stopFollowingSystemScrollerStyle()
        terminal.setEffectiveBackgroundChangeHandler(nil)
        clipboard.deactivate()
        links.deactivate()
        programAttention.close()
        let child = terminal.process.terminateWithEscalation()
        terminal.discardPromisedFiles()
        closeTerminalUI()
        return child.map { child in { @Sendable in child.isComplete } }
    }

    private func closeTerminalUI() {
        guard !terminal.updateUiClosed() else { return }
        // Keep the view alive until SwiftTerm can release any in-flight GPU work.
        Task { [terminal] in
            while (try? await Task.sleep(for: .milliseconds(100))) != nil {
                if terminal.updateUiClosed() { return }
            }
        }
    }

    func foregroundActivity() -> TerminalForeground {
        guard let process = terminal.process, process.running else { return .inactive }
        let sample = process.foregroundJob()
        guard process.running else { return .inactive }
        guard let sample, process.shellPid == sample.shellPID else { return .unknown }
        return TerminalClosePolicy.foreground(
            shellGroup: sample.shellGroup, terminalGroup: sample.group)
    }

    func shellDirectory() -> String? { terminal.process.shellDirectory() }
}

extension SwiftTermSession: LocalProcessTerminalViewDelegate {
    func bellRang(source: LocalProcessTerminalView, style: BellStyle) {
        guard !isClosed else { return }
        if style.playsSound { source.playDefaultBell() }
        onEvent?(.bell)
    }

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        terminal.discardPromisedFiles()
        clipboard.deactivate()
        links.shellExited()
        programAttention.stop()
        onEvent?(.exited(exitCode))
    }

    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        clipboard.deactivate()
        onEvent?(.launchFailed)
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
        // A report is a hint to sample the local shell.
        onEvent?(.directoryReported)
    }
}
