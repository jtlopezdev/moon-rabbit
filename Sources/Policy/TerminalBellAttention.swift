// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

enum TerminalPaneExposure: Equatable {
    case inactiveApplication
    case inactiveTerminal
    case viewed

    init(applicationIsActive: Bool, windowIsKey: Bool, paneIsActive: Bool) {
        if !applicationIsActive {
            self = .inactiveApplication
        } else {
            self = windowIsKey && paneIsActive ? .viewed : .inactiveTerminal
        }
    }
}

enum TerminalBellAction: Equatable {
    case ignore
    case markUnread
    case markUnreadAndBounce

    static func receive(in exposure: TerminalPaneExposure, alreadyUnread: Bool) -> Self {
        guard !alreadyUnread else { return .ignore }
        switch exposure {
        case .viewed: return .ignore
        case .inactiveTerminal: return .markUnread
        case .inactiveApplication: return .markUnreadAndBounce
        }
    }
}
