// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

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
    var minimumViewportSize: CGSize { get }
    var backgroundColor: NSColor { get }
    var isRunning: Bool { get }
    var canLaunch: Bool { get }
    var isClosed: Bool { get }
    var hasScrollableHistory: Bool { get }
    var hasTextSelection: Bool { get }
    var optionAsMetaKey: Bool { get set }
    var isActivePane: (@MainActor () -> Bool)? { get set }
    var attentionSnapshot: TerminalAttentionSnapshot { get }
    // Publish programStatusesChanged after updating the attention snapshot.
    var onEvent: ((TerminalSessionEvent) -> Void)? { get set }
    var onNotification: ((TerminalNotificationMessage) -> Void)? { get set }

    func installAppearance(theme: TerminalTheme)
    func applyTheme(_ theme: TerminalTheme)
    func applyFont(_ font: NSFont)
    func find(_ sender: NSMenuItem)
    func clearScrollback()
    func scrollbackExportData() -> Data
    func zoomText(_ zoom: TerminalTextZoom)
    func performHistoryAction(_ action: TerminalHistoryAction)
    func launch(_ plan: ShellLaunchPlan)
    // Each pane launches once. Natural exit leaves its contents available until close.
    @discardableResult func close() -> TerminalChildReaped?
    func shellDirectory() -> String?
    func foregroundActivity() -> TerminalForeground
}

enum TerminalPaneNotification {
    case attentionChanged
    case contextChanged
    case requested(TerminalNotificationMessage)
}

@MainActor
final class TerminalPane {
    private enum Title {
        case directory
        case fixed(String)
        case shellEnded(TerminalTabTitle.ShellEnd)
    }

    let session: any TerminalSession
    let notificationID = UUID()
    private let notify: ((TerminalPane, TerminalPaneNotification) -> Void)?
    private var title = Title.fixed("Moon Rabbit")
    private var shellName = "Shell"
    private var lastKnownDirectory: String?
    private(set) var hasUnreadBell = false
    private(set) var terminalNotificationToken: UUID?

    var view: NSView { session.view }
    var needsInput: Bool { attentionEpisodes[.needsInput] != nil }

    func attentionNotice(for kind: TerminalTabIndicator) -> TerminalNotice {
        let controller = view.window?.windowController as? TerminalWindowController
        let body = TerminalAttentionPresentation.notificationBody(
            customTitle: controller?.terminalWindow?.customTabTitle, directory: lastKnownDirectory,
            splitPosition: controller?.splitPositionLabel(of: self))
        return TerminalNotice(paneID: notificationID, title: kind.label, body: body)
    }

    var tabIndicator: TerminalTabIndicator? {
        AttentionEpisodes.indicator(in: attentionEpisodes)
    }

    var pickerAttention: (status: TerminalTabIndicator?, question: String?) {
        let snapshot = session.attentionSnapshot
        let status = AttentionEpisodes.indicator(in: visibleEpisodes(in: snapshot))
        let question =
            status == .needsInput ? ProgramAttention.question(for: snapshot.program.statuses) : nil
        return (status, question)
    }

    var requiresCloseConfirmation: Bool {
        !session.isClosed
            && TerminalClosePolicy.requiresConfirmation(
                foreground: session.foregroundActivity(), needsInput: needsInput)
    }

    var attentionEpisodes: [TerminalTabIndicator: UInt64] {
        visibleEpisodes(in: session.attentionSnapshot)
    }

    private func visibleEpisodes(in snapshot: TerminalAttentionSnapshot) -> [TerminalTabIndicator:
        UInt64]
    {
        AttentionEpisodes.visible(snapshot.episodes.current, running: session.isRunning)
    }

    init(
        session: any TerminalSession,
        notify: ((TerminalPane, TerminalPaneNotification) -> Void)? = nil
    ) {
        self.session = session
        self.notify = notify
        session.onNotification = { [weak self] message in
            if let self { self.notify?(self, .requested(message)) }
        }
    }

    func prepare(_ plan: ShellLaunchPlan) {
        shellName = plan.shellName
        lastKnownDirectory = plan.directory
        title = .directory
    }

    func receive(_ event: TerminalSessionEvent) {
        switch event {
        case .exited(let code):
            title = .shellEnded(.exited(code))
            notify?(self, .attentionChanged)
        case .launchFailed:
            title = .shellEnded(.launchFailed)
            notify?(self, .contextChanged)
        case .titleChanged(let title):
            changeTitle(to: title)
            notify?(self, .contextChanged)
        case .programStatusesChanged:
            notify?(self, .attentionChanged)
        case .directoryReported, .backgroundChanged, .bell:
            break
        }
    }

    func recordUnreadBell() { hasUnreadBell = true }

    func unviewedNotificationToken() -> UUID {
        if let terminalNotificationToken { return terminalNotificationToken }
        (view.window as? TerminalWindow)?.watchTabSelection()
        let token = UUID()
        terminalNotificationToken = token
        return token
    }

    func markViewed() -> Bool {
        terminalNotificationToken = nil
        let hadUnreadBell = hasUnreadBell
        hasUnreadBell = false
        return hadUnreadBell
    }

    private func changeTitle(to value: String) {
        guard !session.isClosed, session.isRunning else { return }
        if let explicit = TerminalTabTitle.explicit(value) {
            title = .fixed(explicit)
        } else {
            sampleShellDirectory()
            title = .directory
        }
    }

    @discardableResult
    func sampleShellDirectory() -> String? {
        guard !session.isClosed, session.isRunning, let directory = session.shellDirectory()
        else { return nil }
        if lastKnownDirectory != directory {
            lastKnownDirectory = directory
            notify?(self, .contextChanged)
        }
        return directory
    }

    func captureWorkspaceDirectory() -> String? {
        sampleShellDirectory() ?? lastKnownDirectory
    }

    func localFolderLabel(homeDirectory: String) -> String? {
        TerminalTabTitle.folderLabel(directory: lastKnownDirectory, homeDirectory: homeDirectory)
    }

    func tabTitle(homeDirectory: String) -> TerminalTabTitle {
        switch title {
        case .directory:
            let label = TerminalTabTitle.label(
                directory: lastKnownDirectory, homeDirectory: homeDirectory, shellName: shellName)
            return .standard(label: label, toolTip: lastKnownDirectory ?? label)
        case .fixed(let label):
            return .standard(label: label, toolTip: lastKnownDirectory ?? label)
        case .shellEnded(let end):
            return .shellEnded(end)
        }
    }

    func close() -> TerminalChildReaped? {
        guard !session.isClosed else { return nil }
        sampleShellDirectory()
        hasUnreadBell = false
        terminalNotificationToken = nil
        session.onEvent = nil
        session.onNotification = nil
        let child = session.close()
        notify?(self, .attentionChanged)
        return child
    }
}
