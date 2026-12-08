// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Darwin

@MainActor
final class TerminalPane {
    private enum Title {
        case directory(String?)
        case fixed(String)
        case shellEnded(TerminalTabTitle.ShellEnd)
    }

    let session: any TerminalSession
    let notificationID = UUID()
    private let attentionChanged: ((TerminalPane) -> Void)?
    private var title = Title.fixed("Moon Rabbit")
    private var shellName = "Shell"

    var view: NSView { session.view }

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

    init(session: any TerminalSession, attentionChanged: ((TerminalPane) -> Void)? = nil) {
        self.session = session
        self.attentionChanged = attentionChanged
    }

    func prepare(_ plan: ShellLaunchPlan) {
        shellName = plan.executable.split(separator: "/").last.map(String.init) ?? "Shell"
        title = .directory(plan.directory)
    }

    func receive(_ event: TerminalSessionEvent) {
        switch event {
        case .exited(let code):
            title = .shellEnded(.exited(code))
            attentionChanged?(self)
        case .launchFailed:
            title = .shellEnded(.launchFailed)
        case .titleChanged(let title):
            changeTitle(to: title)
        case .programStatusesChanged:
            attentionChanged?(self)
        case .directoryReported, .backgroundChanged:
            break
        }
    }

    private func changeTitle(to value: String) {
        guard !session.isClosed, session.isRunning else { return }
        if let explicit = TerminalTabTitle.explicit(value) {
            title = .fixed(explicit)
        } else {
            title = .directory(session.shellDirectory())
        }
    }

    func refreshDirectory() -> Bool {
        guard case .directory(let previous) = title, session.isRunning, !session.isClosed,
            let directory = session.shellDirectory(), directory != previous
        else { return false }
        title = .directory(directory)
        return true
    }

    func tabTitle(homeDirectory: String) -> TerminalTabTitle {
        switch title {
        case .directory(let directory):
            let label = TerminalTabTitle.label(
                directory: directory, homeDirectory: homeDirectory, shellName: shellName)
            return .standard(label: label, toolTip: directory ?? label)
        case .fixed(let label):
            return .standard(label: label, toolTip: label)
        case .shellEnded(let end):
            return .shellEnded(end)
        }
    }

    func close() {
        guard !session.isClosed else { return }
        session.onEvent = nil
        session.close()
        attentionChanged?(self)
    }
}

func isUsableLocalDirectory(_ path: String) -> Bool {
    guard path.hasPrefix("/"), !path.utf8.contains(0) else { return false }
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        && isDirectory.boolValue && access(path, X_OK) == 0
}
