struct AgentStatus: Sendable {
    let application: String?
    let isBlocked: Bool

    var needsInput: Bool {
        isBlocked && (application == "codex" || application == "claude-code")
    }
}

enum AgentAttention {
    static func needsInput(for records: [AgentStatus]) -> Bool {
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
