// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

enum TerminalForeground: Equatable {
    case inactive
    case shell
    case job
    case unknown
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

    static func requiresConfirmation(foreground: TerminalForeground, needsInput: Bool) -> Bool {
        foreground != .inactive && (needsInput || foreground != .shell)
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
