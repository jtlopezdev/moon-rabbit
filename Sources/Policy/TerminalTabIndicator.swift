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
