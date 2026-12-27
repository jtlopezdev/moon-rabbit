// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
protocol TerminalViewport: NSView {
    func placeViewport(in frame: CGRect, retaining height: CGFloat?)
}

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
    var outputDrainTimedOut: Bool { get }
    var canLaunch: Bool { get }
    var isClosed: Bool { get }
    var hasScrollableHistory: Bool { get }
    var supportsSemanticHistory: Bool { get }
    var isScrolledBack: Bool { get }
    var hasTextSelection: Bool { get }
    var optionAsMetaKey: Bool { get set }
    var isActivePane: (@MainActor () -> Bool)? { get set }
    var attentionEpisodes: [TerminalTabIndicator: UInt64] { get }
    // Publish programStatusesChanged after updating attentionEpisodes.
    var onEvent: ((TerminalSessionEvent) -> Void)? { get set }
    var onNotification: ((TerminalNotificationMessage) -> Void)? { get set }

    func installAppearance(theme: TerminalTheme)
    func applyTheme(_ theme: TerminalTheme)
    func applyFont(_ font: NSFont)
    func find(_ sender: NSMenuItem)
    func prepareFileInsertion() -> TerminalFileInsertion?
    func clearScrollback()
    func scrollbackExportData() -> Data
    func zoomText(_ zoom: TerminalTextZoom)
    func performHistoryAction(_ action: TerminalHistoryAction)
    func launch(_ plan: ShellLaunchPlan)
    // Each pane launches once. Natural exit leaves its contents available until close.
    @discardableResult func close() -> TerminalChildReaped?
    func directorySample() -> ShellDirectorySample
    func foregroundActivity() -> TerminalForeground
    func closeActivity() -> TerminalCloseActivity
}

struct TerminalProtectedWork: Hashable {
    let paneID: UUID
    let activity: TerminalCloseActivity
}

enum TerminalPaneNotification {
    case attentionChanged(TerminalPaneAttention, TerminalAttentionPresentation)
    case contextChanged
    case requested(TerminalNotificationMessage)
}

@MainActor
final class TerminalPane {
    private enum Title: Equatable {
        case directory
        case fixed(String)
        case shellEnded(TerminalTabTitle.ShellEnd)
    }

    let session: any TerminalSession
    let notificationID = UUID()
    private let notify: ((TerminalPane, TerminalPaneNotification) -> Void)?
    private var title = Title.fixed("Moon Rabbit")
    private var shellName = "Shell"
    var codexServer: CodexServer? {
        didSet { if oldValue !== codexServer { oldValue?.stop() } }
    }
    private var lastKnownDirectory: String?
    private var observedLiveDirectory = false
    private(set) var hasUnreadBell = false
    private(set) var terminalNotificationToken: UUID?

    var view: NSView { session.view }
    var needsInput: Bool { attentionEpisodes[.needsInput] != nil }

    func attentionNotice(
        for kind: TerminalTabIndicator, presentation: TerminalAttentionPresentation
    ) -> TerminalNotice {
        let body = presentation.notificationBody(directory: lastKnownDirectory)
        return TerminalNotice(paneID: notificationID, title: kind.label, body: body)
    }

    var protectedWork: TerminalProtectedWork? {
        guard !session.isClosed else { return nil }
        let activity = session.closeActivity()
        guard activity.requiresConfirmation(needsInput: needsInput) else { return nil }
        return TerminalProtectedWork(paneID: notificationID, activity: activity)
    }

    var attentionEpisodes: [TerminalTabIndicator: UInt64] {
        guard !session.isClosed else { return [:] }
        return AttentionEpisodes.visible(session.attentionEpisodes, running: session.isRunning)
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

    func receive(
        _ event: TerminalSessionEvent,
        presentAttention: (TerminalPaneAttention) -> TerminalAttentionPresentation = { _ in
            .detached
        }
    ) {
        switch event {
        case .exited(let code):
            codexServer = nil
            title = .shellEnded(session.outputDrainTimedOut ? .drainTimedOut(code) : .exited(code))
            publishAttention(presentAttention)
        case .launchFailed:
            codexServer = nil
            title = .shellEnded(.launchFailed)
            notify?(self, .contextChanged)
        case .titleChanged(let title):
            changeTitle(to: title)
        case .programStatusesChanged:
            publishAttention(presentAttention)
        case .directoryReported, .backgroundChanged, .bell:
            break
        }
    }

    private func publishAttention(
        _ present: (TerminalPaneAttention) -> TerminalAttentionPresentation
    ) {
        // An alert or exit can precede the first title poll. Resolve the launch
        // folder before the picker and notification capture the pane's context.
        if !observedLiveDirectory { _ = recordShellDirectory() }
        let update = TerminalPaneAttention(paneID: notificationID, indicator: tabIndicator)
        let presentation = present(update)
        notify?(self, .attentionChanged(update, presentation))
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
        let previous = (title, lastKnownDirectory)
        if let explicit = TerminalTabTitle.explicit(value) {
            title = .fixed(explicit)
        } else {
            // The picker must never match the old title against the new folder.
            _ = recordShellDirectory()
            title = .directory
        }
        if previous != (title, lastKnownDirectory) { notify?(self, .contextChanged) }
    }

    @discardableResult
    func sampleShellDirectory() -> String? {
        let previous = lastKnownDirectory
        let current = recordShellDirectory()
        if lastKnownDirectory != previous { notify?(self, .contextChanged) }
        return current
    }

    private func recordShellDirectory() -> String? {
        guard !session.isClosed else { return nil }
        let sample = session.directorySample()
        guard let directory = sample.destination(observedLiveDirectory: observedLiveDirectory)
        else { return nil }
        if sample.current != nil { observedLiveDirectory = true }
        lastKnownDirectory = directory
        return sample.hasChild ? directory : nil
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

}

extension TerminalPane {
    func close() -> TerminalChildReaped? {
        codexServer = nil
        guard !session.isClosed else { return nil }
        sampleShellDirectory()
        hasUnreadBell = false
        terminalNotificationToken = nil
        session.onEvent = nil
        session.onNotification = nil
        let child = session.close()
        let update = TerminalPaneAttention(paneID: notificationID, indicator: nil)
        notify?(self, .attentionChanged(update, .detached))
        return child
    }
}
