// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

enum TerminalTabIndicator: CaseIterable, Hashable, Sendable {
    case needsInput
    case resultReady

    static func across(_ indicators: [Self]) -> Self? {
        terminalTabIndicator(
            needsInput: indicators.contains(.needsInput),
            hasReadyResult: indicators.contains(.resultReady))
    }

    var label: String {
        switch self {
        case .needsInput: "Needs Input"
        case .resultReady: "Result Ready"
        }
    }
}

func terminalTabIndicator(needsInput: Bool, hasReadyResult: Bool) -> TerminalTabIndicator? {
    if needsInput { return .needsInput }
    return hasReadyResult ? .resultReady : nil
}

enum TerminalTabBadgeContent: Equatable {
    case program(TerminalTabIndicator)
    case bell

    var label: String {
        switch self {
        case .program(let indicator): indicator.label
        case .bell: "Bell Rang"
        }
    }
}

func terminalTabBadge(program: TerminalTabIndicator?, hasUnreadBell: Bool)
    -> TerminalTabBadgeContent?
{
    if let program { return .program(program) }
    return hasUnreadBell ? .bell : nil
}
