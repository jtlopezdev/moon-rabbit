// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

enum TerminalTabIndicator: CaseIterable, Hashable, Sendable {
    case needsInput
    case resultReady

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
    case needsInput(source: String?)
    case resultReady
    case bell

    var label: String {
        switch self {
        case .needsInput(let source):
            let status = TerminalTabIndicator.needsInput.label
            return source.map { "\(status) · \($0)" } ?? status
        case .resultReady: return TerminalTabIndicator.resultReady.label
        case .bell: return "Bell Rang"
        }
    }
}

func terminalTabBadge(
    panes: [TerminalTabIndicator?], split: SplitDirection?, hasUnreadBell: Bool
) -> TerminalTabBadgeContent? {
    let waiting = panes.indices.filter { panes[$0] == .needsInput }
    if let first = waiting.first {
        let source =
            waiting.count > 1 ? "Both panes" : split?.panePositionLabel(isPrimary: first == 0)
        return .needsInput(source: source)
    }
    if panes.contains(.resultReady) { return .resultReady }
    return hasUnreadBell ? .bell : nil
}
