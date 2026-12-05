// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct ProgramStatus: Sendable {
    enum State: Sendable {
        case blocked, done, working, other
    }

    let id: String
    let state: State
    let isAcknowledged: Bool
    let app: String?

    init(id: String, state: State, isAcknowledged: Bool, app: String? = nil) {
        self.id = id
        self.state = state
        self.isAcknowledged = isAcknowledged
        self.app = app
    }

    var needsInput: Bool { state == .blocked }
    var hasReadyResult: Bool { state == .done && id.isEmpty && !isAcknowledged }
    var isActiveCodexRoot: Bool {
        id.isEmpty && app == "codex" && (state == .working || needsInput)
    }
    var canUseCodexTitle: Bool { isActiveCodexRoot && state == .working }

    func consideringCodexTitle(requiresAction: Bool) -> Self {
        // Codex can ask an asynchronous question and continue reporting working.
        guard requiresAction, canUseCodexTitle else { return self }
        return Self(id: id, state: .blocked, isAcknowledged: isAcknowledged, app: app)
    }
}

enum ProgramAttention {
    static func codexTitleRequiresAction(_ title: String) -> Bool {
        let activityTitle = title.dropFirst(title.hasPrefix("● ") ? 2 : 0)
        guard activityTitle.hasPrefix("[ ! ] ") || activityTitle.hasPrefix("[ . ] ") else {
            return false
        }
        let description = activityTitle.dropFirst("[ ! ] ".count)
        return description == "Action Required" || description.hasPrefix("Action Required | ")
    }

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
