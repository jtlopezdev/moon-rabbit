import Testing

@testable import MoonRabbit

struct AgentAttentionTests {
    @Test(arguments: ["codex", "claude-code"])
    func recognizesExplicitBlocksFromSupportedAgents(application: String) {
        let blocked = AgentStatus(application: application, isBlocked: true)
        let working = AgentStatus(application: application, isBlocked: false)
        #expect(!AgentAttention.needsInput(for: [working]))
        #expect(AgentAttention.needsInput(for: [working, blocked]))
        #expect(AgentAttention.needsInput(for: [blocked, working]))
    }

    @Test
    func ignoresAbsentAndUnrecognizedAgentReports() {
        let unknown = AgentStatus(application: "other-agent", isBlocked: true)
        let unnamed = AgentStatus(application: nil, isBlocked: true)
        #expect(!AgentAttention.needsInput(for: []))
        #expect(!AgentAttention.needsInput(for: [unknown, unnamed]))
    }

    @Test
    func jumpsForwardThenWrapsInTabOrder() {
        let tabs = [true, false, true, false, true]
        #expect(AgentAttention.nextTab(after: 0, in: tabs) == 2)
        #expect(AgentAttention.nextTab(after: 2, in: tabs) == 4)
        #expect(AgentAttention.nextTab(after: 4, in: tabs) == 0)
    }

    @Test
    func startsAtTheFirstMatchWithoutACurrentTab() {
        let tabs = [false, true, true]
        #expect(AgentAttention.nextTab(after: nil, in: tabs) == 1)
        #expect(AgentAttention.nextTab(after: -1, in: tabs) == 1)
        #expect(AgentAttention.nextTab(after: tabs.count, in: tabs) == 1)
    }

    @Test
    func staysPutWhenThereIsNoOtherMatch() {
        #expect(AgentAttention.nextTab(after: nil, in: []) == nil)
        #expect(AgentAttention.nextTab(after: 1, in: [false, true, false]) == nil)
        #expect(AgentAttention.nextTab(after: 0, in: [false, false]) == nil)
    }
}
