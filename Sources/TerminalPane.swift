// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Darwin

enum TerminalPaneNotification {
    case attentionChanged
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
    var usesDirectoryTitle: Bool {
        if case .directory = title { return true }
        return false
    }

    var needsInput: Bool { attentionEpisodes[.needsInput] != nil }

    var tabIndicator: TerminalTabIndicator? {
        let episodes = attentionEpisodes
        return terminalTabIndicator(
            needsInput: episodes[.needsInput] != nil, hasReadyResult: episodes[.resultReady] != nil)
    }

    var requiresCloseConfirmation: Bool {
        !session.isClosed
            && TerminalClosePolicy.requiresConfirmation(
                foreground: session.foregroundActivity(), needsInput: needsInput)
    }

    var attentionEpisodes: [TerminalTabIndicator: UInt64] {
        guard !session.isClosed else { return [:] }
        var episodes = session.attentionEpisodes
        if !session.isRunning { episodes[.needsInput] = nil }
        return episodes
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
        shellName = plan.executable.split(separator: "/").last.map(String.init) ?? "Shell"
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
        case .titleChanged(let title):
            changeTitle(to: title)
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
        lastKnownDirectory = directory
        return directory
    }

    func captureWorkspaceDirectory() -> String? {
        sampleShellDirectory() ?? lastKnownDirectory
    }

    func tabTitle(homeDirectory: String) -> TerminalTabTitle {
        switch title {
        case .directory:
            let label = TerminalTabTitle.label(
                directory: lastKnownDirectory, homeDirectory: homeDirectory, shellName: shellName)
            return .standard(label: label, toolTip: lastKnownDirectory ?? label)
        case .fixed(let label):
            return .standard(label: label, toolTip: label)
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

func isUsableLocalDirectory(_ path: String) -> Bool {
    guard path.hasPrefix("/"), !path.utf8.contains(0) else { return false }
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        && isDirectory.boolValue && access(path, X_OK) == 0
}
