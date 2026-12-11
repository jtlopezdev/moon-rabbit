import Testing

@testable import MoonRabbit

struct AttentionEpisodesTests {
    @Test(arguments: [
        (true, [TerminalTabIndicator.needsInput: UInt64(1), .resultReady: 2]),
        (false, [.resultReady: 2]),
    ])
    func keepsResultsVisibleAfterThePipelineExits(
        running: Bool, expected: [TerminalTabIndicator: UInt64]
    ) {
        let episodes: [TerminalTabIndicator: UInt64] = [.needsInput: 1, .resultReady: 2]
        let visible = AttentionEpisodes.visible(episodes, running: running)
        #expect(visible == expected)
        #expect(AttentionEpisodes.indicator(in: visible) == (running ? .needsInput : .resultReady))
    }

    @Test
    func updatingAQuestionKeepsItsWaitingEpisodeInTheSnapshot() {
        let empty = TerminalAttentionSnapshot()
        let initial = ProgramStatus(
            id: "", state: .blocked, isAcknowledged: false, question: "Ship?")
        let revised = ProgramStatus(
            id: "", state: .blocked, isAcknowledged: false, question: "Wait?")
        let waiting = empty.updatingProgram(empty.program.receivingStatus(initial))
        let updated = waiting.updatingProgram(waiting.program.receivingStatus(revised))
        #expect(AttentionEpisodes.indicator(in: empty.episodes.current) == nil)
        #expect(AttentionEpisodes.indicator(in: updated.episodes.current) == .needsInput)
        #expect(updated.episodes == waiting.episodes)
        #expect(ProgramAttention.question(for: waiting.program.statuses) == "Ship?")
        #expect(ProgramAttention.question(for: updated.program.statuses) == "Wait?")
    }

    @Test
    func duplicatesKeepTheirEpisodeAndResolvedAttentionCanRearm() throws {
        let idle = AttentionEpisodes()
        let blocked = [ProgramStatus(id: "", state: .blocked, isAcknowledged: false)]
        let waiting = idle.observing(blocked)
        let first = try #require(waiting.current[.needsInput])
        #expect(waiting.observing(blocked) == waiting)
        let cleared = waiting.observing([])
        #expect(cleared.current.isEmpty)
        #expect(cleared.observing(blocked).current[.needsInput] != first)
        #expect(idle.current.isEmpty)
    }

    @Test
    func resultsAndInputHaveIndependentEpisodes() throws {
        let done = ProgramStatus(id: "", state: .done, isAcknowledged: false)
        let question = ProgramStatus(id: "child", state: .blocked, isAcknowledged: false)
        let finished = AttentionEpisodes().observing([done])
        let result = try #require(finished.current[.resultReady])
        let combined = finished.observing([question, done])
        #expect(combined.current[.resultReady] == result)
        #expect(combined.current[.needsInput] != nil)
        let acknowledged = combined.observing([question, done.acknowledged])
        #expect(acknowledged.current[.resultReady] == nil)
        #expect(acknowledged.current[.needsInput] == combined.current[.needsInput])
        #expect(acknowledged.observing([done]).current[.resultReady] != result)
    }
}
