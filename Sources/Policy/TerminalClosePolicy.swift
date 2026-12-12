// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

enum TerminalForeground: Hashable {
    case inactive
    case shell
    case job
    case unknown
}

struct TerminalCloseActivity: Hashable {
    let foreground: TerminalForeground
    let job: TerminalForegroundJob?
    let shellReplaced: Bool
    let stoppedGroups: Set<Int32>

    init(
        foreground: TerminalForeground, job: TerminalForegroundJob? = nil,
        shellReplaced: Bool = false, stoppedGroups: Set<Int32> = []
    ) {
        self.foreground = foreground
        self.job = job
        self.shellReplaced = shellReplaced
        self.stoppedGroups = stoppedGroups
    }

    func requiresConfirmation(needsInput: Bool) -> Bool {
        guard foreground != .inactive else { return false }
        return foreground != .shell || needsInput || shellReplaced || !stoppedGroups.isEmpty
    }
}

enum TerminalClosePrompt: Equatable, Sendable {
    case close
    case closePane
    case closeTab
    case quit(Int)
}

enum TerminalQuitDecision: Equatable {
    case wait
    case cancel
    case proceed
    case confirm(Int)
}

enum TerminalClosePolicy {
    static func foreground(shellGroup: Int32, terminalGroup: Int32?) -> TerminalForeground {
        guard shellGroup > 0, let terminalGroup, terminalGroup > 0 else { return .unknown }
        return shellGroup == terminalGroup ? .shell : .job
    }

    static func quit<Session: Hashable>(
        pending: TerminalClosePrompt?, isWaiting: Bool, protectedSessions: Set<Session>,
        approvedSessions: Set<Session>
    ) -> TerminalQuitDecision {
        if isWaiting { return .wait }
        if case .quit = pending { return .wait }
        if pending != nil { return .cancel }
        return protectedSessions.isSubset(of: approvedSessions)
            ? .proceed : .confirm(protectedSessions.count)
    }
}
