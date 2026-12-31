import Testing

@testable import MoonRabbit

struct AttentionEpisodesTests {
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
        #expect(AttentionEpisodes.visible(combined.current, running: true) == combined.current)
        #expect(AttentionEpisodes.visible(combined.current, running: false) == finished.current)
        let acknowledged = combined.observing([question, done.acknowledged])
        #expect(acknowledged.current[.resultReady] == nil)
        #expect(acknowledged.current[.needsInput] == combined.current[.needsInput])
        #expect(acknowledged.observing([done]).current[.resultReady] != result)
    }
}

struct AttentionNotificationChangeTests {
    @Test(arguments: [false, true])
    func onlyNewEpisodesRequestDeliveryInTheBackground(inBackground: Bool) {
        let observed = AttentionNotificationChange.observe(episode: 2, deliver: inBackground)
        expectPolicy(
            AttentionNotificationChange.reconcile(from:to:inBackground:),
            ((nil, nil, inBackground), .unchanged), ((1, 1, inBackground), .unchanged),
            ((1, nil, inBackground), .clear), ((nil, 2, inBackground), observed),
            ((1, 2, inBackground), observed))
    }
}
