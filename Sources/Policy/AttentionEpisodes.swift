// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct AttentionEpisodes: Equatable, Sendable {
    private(set) var current: [TerminalTabIndicator: UInt64] = [:]
    private var revision: UInt64 = 0

    static func visible(
        _ episodes: [TerminalTabIndicator: UInt64], running: Bool
    ) -> [TerminalTabIndicator: UInt64] {
        var visible = episodes
        if !running { visible[.needsInput] = nil }
        return visible
    }

    static func indicator(in episodes: [TerminalTabIndicator: UInt64]) -> TerminalTabIndicator? {
        terminalTabIndicator(
            needsInput: episodes[.needsInput] != nil, hasReadyResult: episodes[.resultReady] != nil)
    }

    func observing(_ statuses: [ProgramStatus]) -> Self {
        var next = self
        next.observe(.needsInput, present: ProgramAttention.needsInput(for: statuses))
        next.observe(.resultReady, present: statuses.contains(where: \.hasReadyResult))
        return next
    }

    private mutating func observe(_ kind: TerminalTabIndicator, present: Bool) {
        guard present else {
            current[kind] = nil
            return
        }
        guard current[kind] == nil else { return }
        revision &+= 1
        current[kind] = revision
    }
}

struct TerminalAttentionSnapshot: Sendable {
    let program: ProgramAttentionState
    let episodes: AttentionEpisodes

    init() {
        self.init(program: ProgramAttentionState(), episodes: AttentionEpisodes())
    }

    private init(program: ProgramAttentionState, episodes: AttentionEpisodes) {
        self.program = program
        self.episodes = episodes
    }

    func updatingProgram(_ updated: ProgramAttentionState) -> Self {
        Self(program: updated, episodes: episodes.observing(updated.statuses))
    }
}
