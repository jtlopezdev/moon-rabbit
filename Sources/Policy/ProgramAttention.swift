// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct ProgramStatus: Sendable {
    enum State: Sendable {
        case blocked, done, other
    }

    let id: String
    let state: State
    let isAcknowledged: Bool

    var needsInput: Bool { state == .blocked }
    var hasReadyResult: Bool { state == .done && id.isEmpty && !isAcknowledged }
}

enum ProgramAttention {
    static func needsInput(for records: [ProgramStatus]) -> Bool {
        records.contains(where: \.needsInput)
    }

    static func nextTab(after current: Int?, in tabsNeedingInput: [Bool]) -> Int? {
        guard let current, tabsNeedingInput.indices.contains(current) else {
            return tabsNeedingInput.firstIndex(of: true)
        }
        return tabsNeedingInput[(current + 1)...].firstIndex(of: true)
            ?? tabsNeedingInput[..<current].firstIndex(of: true)
    }
}
